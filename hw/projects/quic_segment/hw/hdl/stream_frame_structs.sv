package stream_frame_structs;
    typedef struct packed {
        // 0 if the header was not extracted owing to the packet not starting with
        // a stream frame.
        logic is_valid;
        logic has_offset;
        logic has_len;
        logic is_last;
        logic [61:0] stream_id;
        logic [61:0] offset;
        logic [61:0] length;
        logic [7:0] stream_id_size;
        logic [7:0] stream_id_and_offset_size;
    } stream_frame_header_info;
endpackage
