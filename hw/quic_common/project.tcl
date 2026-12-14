# Library definition. Existing projects keep their current entry points until
# migrated; this file does not change how they currently load shared sources.
dict create \
    schema_version 1 \
    name quic_common \
    kind library \
    project_directory . \
    hardware_directory . \
    rtl [dict create \
        files {inter_structs.sv} \
        directories {.} \
        include_directories {.} \
    ] \
    dependencies {} \
    package [dict create \
        vendor NetFPGA \
        library NetFPGA \
        version 1.0 \
        description {Shared QUIC types and header processing RTL} \
    ]
