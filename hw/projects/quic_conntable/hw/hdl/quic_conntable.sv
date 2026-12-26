// The QUIC connection table module accepts a UDP 4-tuple, QUIC connection
// ID, and encoded packet number and returns its cryptographic parameters,
// and decoded (i.e. full-length) packet number. (Packet number decoding entails
// holding the most recently processed packet number as internal state:
// this has to be updated with each read.)

// It provides a simple parallel interface for requesting this information,
// and a similar interface for adding new parameters.

// There is no AXI interface: this is implemented separately to minimize
// complexity in the table itself.

// As a limitation, we will assume the destination connection ID length is
// known prior to any lookup.

import quic_conn_structs::*;

module quic_conntable #(
    // Must be a power of two
    parameter NUM_ENTRIES=1024,
    localparam ADDRESS_BITS=$clog2(NUM_ENTRIES)
)   (
    input clk,
    input rst,
    // High when a new operation is ready to be started.
    // The values of start_read and start_write have no effect unless this is
    // 1.
    output ready,

    // Key needed to read or write to the connection table.
    input quic_conn_key key,

    // Packet number for decoding during the connection table lookup.
    input [1:0] packet_no_length,
    input [31:0] packet_no,

    input quic_conn_value w_value,
    output quic_conn_lookup_result r_value,

    // 1 when the operation is complete and ready will be 1 next cycle.
    output op_complete,
    // 1 if r_value is a valid set of connection parameters
    output r_value_v,
    // Asserted when a delete succeeds
    output delete_v,

    // Read on rising edge. Indicate the beginning of a read, write or delete operation.
    input start_read,
    input start_write,
    input start_delete

);
    typedef enum logic [2:0] { 
        // Default value for the RAM is 0, so EMPTY
        EMPTY,
        FULL,
        DELETED
    } slot_state;

    typedef enum logic [1:0] {
        READ,
        WRITE,
        DELETE
    } op_type;

    typedef struct packed {
        quic_conn_key key;
        quic_conn_value value;
        slot_state state;
    } quic_conntable_entry;

    wire quic_conntable_entry read_entry;
    wire quic_conntable_entry entry_to_write;

    wire [ADDRESS_BITS-1:0] addra;
    wire wr_en;
    wire rd_en;

    xpm_memory_spram #(
        .ADDR_WIDTH_A(ADDRESS_BITS),
        // Force URAM, in order to check timing works with URAM and not
        // introduce sudden timing failures later when we increase the RAM size.
        .MEMORY_PRIMITIVE("ultra"),
        .READ_DATA_WIDTH_A($bits(quic_conntable_entry)),
        .WRITE_DATA_WIDTH_A($bits(quic_conntable_entry)),
        .READ_LATENCY_A(2),
        .MEMORY_SIZE($bits(quic_conntable_entry)*NUM_ENTRIES)
    ) storage
    (
        .clka(clk),
        .rsta(rst),
        .dina(entry_to_write),
        .addra(addra),
        .wea(wr_en),
        .douta(read_entry),
        .ena (rd_en || wr_en),
        .regcea(1),
        .injectdbiterra(0),
        .injectsbiterra(0),
        .sleep(0)
    );


    typedef enum { 
        READY,
        HASHING_INPUT,
        // First cycle of entry lookup, when nothing has been returned
        // by the RAM yet.
        START_LOOKING_UP_ENTRY_1,
        // Second cycle of entry lookup, still nothing returned by the RAM
        START_LOOKING_UP_ENTRY_2,
        // Entry lookup when the output of the RAM is valid.
        LOOKING_UP_ENTRY,

        DELETING_ENTRY,

        // Post entry lookup:
        WRITING_WHOLE_ENTRY,

        // Computing the packet number requires a few 32 bit adds, so a pipeline
        // is desirable.
        COMPUTING_OUTPUT_PACKET_NUM,
        WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING
    } state_t;

    state_t state;
    assign ready = state == READY;

    quic_conn_key key_r;
    reg [31:0] packet_no_r;
    reg [1:0] packet_no_length_r;

    reg [31:0] hash_r;

    op_type op_type_r;
    wire [31:0] hash;


    reg [ADDRESS_BITS-1:0] slot_offset;
    wire [ADDRESS_BITS-1:0] start_slot = ADDRESS_BITS'(hash_r);
    wire [ADDRESS_BITS-1:0] current_slot = slot_offset + start_slot;
    //assign addra = current_slot;
    assign addra = current_slot;
    assign rd_en = state == LOOKING_UP_ENTRY || state == START_LOOKING_UP_ENTRY_1
        || state == START_LOOKING_UP_ENTRY_2;

    wire read_entry_matches =
        read_entry.key == key_r 
        && read_entry.state == FULL
        && state == LOOKING_UP_ENTRY;

    wire read_entry_empty =
        read_entry.state == EMPTY
        && state == LOOKING_UP_ENTRY;

    reg found_match;

    assign wr_en = state == WRITING_WHOLE_ENTRY
        || (state == WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING && found_match)
        || (state == DELETING_ENTRY && found_match);

    hasher hasher (
        .conn_key(key_r),
        .hash    (hash)
    );

    quic_conn_value matching_value;
    quic_conn_value w_value_r;
    wire quic_conn_value matching_value_with_updated_packet_no;

    reg [61:0] computed_full_packet_no_r;

    assign entry_to_write.state = state == DELETING_ENTRY ? DELETED : FULL;
    assign entry_to_write.key = key_r;
    assign entry_to_write.value = state == WRITING_WHOLE_ENTRY ? w_value_r
        : state == WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING ? matching_value_with_updated_packet_no
        : '0;

    assign r_value.crypto_params = matching_value.crypto_params;
    assign r_value.decoded_packet_number = computed_full_packet_no_r;
    assign op_complete = state == WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING ||
        state == DELETING_ENTRY ||
        state == WRITING_WHOLE_ENTRY;

    assign r_value_v = state == WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING && found_match;
    assign delete_v = state == DELETING_ENTRY && found_match;

    wire [61:0] computed_full_packet_no;
    wire full_packet_no_v;
    quic_packet_number_calc quic_packet_number_calc (
        .clk(clk),
        .reset(rst),

        .input_valid(state == LOOKING_UP_ENTRY
            && read_entry_matches && op_type_r == READ),
        .truncated_pn    (packet_no_r),
        .packet_no_length(packet_no_length_r),
        .largest_pn      (read_entry.value.most_recent_packet_number),
        .full_packet_no  (computed_full_packet_no),
        .output_valid    (full_packet_no_v)
    );


    assign matching_value_with_updated_packet_no = '{
        crypto_params: matching_value.crypto_params,
        most_recent_packet_number: computed_full_packet_no_r > matching_value.most_recent_packet_number
        ? computed_full_packet_no_r : matching_value.most_recent_packet_number
    };

    always_ff @(posedge clk) begin
        if(rst) begin
            state <= READY;                    // The slot used to look up the matching entry is the

            key_r <= '0;
            op_type_r <= READ;
            slot_offset <= '0;
            matching_value <= '0;
            found_match <= '0;
            w_value_r <= '0;
            hash_r <= '0;
            packet_no_r <= '0;
            packet_no_length_r <= '0;
            computed_full_packet_no_r <= '0;
            
        end else begin
            if(state == READY) begin
                if(start_read) begin
                    op_type_r <= READ;
                    state <= HASHING_INPUT;
                    packet_no_r <= packet_no;
                    packet_no_length_r <= packet_no_length;
                end

                if(start_write) begin
                    op_type_r <= WRITE;
                    state <= HASHING_INPUT;
                    w_value_r <= w_value;
                end

                if(start_delete) begin
                    op_type_r <= DELETE;
                    state <= HASHING_INPUT;
                end
                slot_offset <= '0;
                key_r <= key;
            end else if(state == HASHING_INPUT) begin
                hash_r <= hash;
                state <= START_LOOKING_UP_ENTRY_1;
            end else if(state == LOOKING_UP_ENTRY ||
                state == START_LOOKING_UP_ENTRY_1
                || state == START_LOOKING_UP_ENTRY_2) begin

                if(read_entry_empty || read_entry_matches) begin
                    found_match <= read_entry_matches;
                    matching_value <= read_entry.value;
                    if(op_type_r == READ) begin
                        if(read_entry_matches) begin
                            state <= COMPUTING_OUTPUT_PACKET_NUM;
                        end else begin
                            // No packet number to compute, just straight up output the failure.
                            state <= WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING;
                        end
                    end else if(op_type_r == WRITE) begin
                        state <= WRITING_WHOLE_ENTRY;
                    end else if(op_type_r == DELETE) begin
                        state <= DELETING_ENTRY;
                    end
                    // The slot used to look up the matching entry is two slots
                    // back, due to the 2-cycle read latency.
                    slot_offset <= slot_offset - 2;
                end else begin
                    slot_offset <= slot_offset + 1;
                end

                if(state == START_LOOKING_UP_ENTRY_1) begin
                    state <= START_LOOKING_UP_ENTRY_2;                    
                end

                if(state == START_LOOKING_UP_ENTRY_2) begin
                    state <= LOOKING_UP_ENTRY;                    
                end
            end else if(state == COMPUTING_OUTPUT_PACKET_NUM) begin
                if(full_packet_no_v) begin
                    computed_full_packet_no_r <= computed_full_packet_no;
                    state <= WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING;
                end
            end else if(state == WRITING_WHOLE_ENTRY
                || state == WRITING_UPDATED_PACKET_NUM_AND_OUTPUTING
                || state == DELETING_ENTRY) begin
                state <= READY;
            end
        end
    end
endmodule
