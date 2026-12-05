use std::{env, error::Error, fs, io::Cursor};

use qorchestrator_protocol::job_capnp;

fn write_request(path: &str) -> Result<(), Box<dyn Error>> {
    let mut message = capnp::message::Builder::new_default();
    {
        let mut request = message.init_root::<job_capnp::job_request::Builder>();
        request.set_protocol_version(1);
        request
            .reborrow()
            .init_query_result()
            .set_job_id("rust-to-beam-fixture");
    }

    let mut bytes = Vec::new();
    capnp::serialize::write_message(&mut bytes, &message)?;
    fs::write(path, bytes)?;
    Ok(())
}

fn read_request(path: &str) -> Result<(), Box<dyn Error>> {
    let bytes = fs::read(path)?;
    let reader = capnp::serialize::read_message(
        &mut Cursor::new(bytes),
        capnp::message::ReaderOptions::new(),
    )?;
    let request = reader.get_root::<job_capnp::job_request::Reader>()?;

    if request.get_protocol_version() != 1 {
        return Err("unexpected protocol version".into());
    }

    match request.which()? {
        job_capnp::job_request::Which::QueryResult(control) => {
            let control = control?;
            let job_id = control.get_job_id()?;
            if job_id != "beam-to-rust-fixture" {
                return Err(format!("unexpected job id: {job_id:?}").into());
            }
        }
        _ => return Err("expected queryResult request".into()),
    }

    println!("Rust decoded BEAM Cap'n Proto JobRequest");
    Ok(())
}

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<String> = env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("write") => write_request(args.get(2).ok_or("missing output path")?),
        Some("read") => read_request(args.get(2).ok_or("missing input path")?),
        _ => Err("usage: capnp_interop (write|read) PATH".into()),
    }
}
