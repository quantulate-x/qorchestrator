fn main() {
    println!("cargo:rerun-if-changed=../schemas/qci.capnp");
    println!("cargo:rerun-if-changed=../schemas/job.capnp");

    capnpc::CompilerCommand::new()
        .src_prefix("../schemas")
        .import_path("../schemas")
        .file("../schemas/qci.capnp")
        .file("../schemas/job.capnp")
        .run()
        .expect("failed to generate pinned QCI and QOrchestrator Cap'n Proto bindings");
}
