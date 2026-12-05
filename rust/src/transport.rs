//! Length-prefixed framing for the QOrchestrator BEAM Port boundary.
//!
//! The four-byte big-endian length prefix matches Erlang Port `{packet, 4}`.
//! The frame body is exactly one standard Cap'n Proto serialized message.
//! Framing is transport-only; it does not alter the Cap'n Proto wire format.

use std::io::{self, Read, Write};

/// Maximum serialized message size accepted by the Port boundary.
pub const MAX_FRAME_BYTES: usize = 64 * 1024 * 1024;

/// Read one frame. A clean EOF before any header byte returns `Ok(None)`.
/// A truncated header/body, empty frame, or oversized frame is rejected.
pub fn read_frame<R: Read>(reader: &mut R) -> io::Result<Option<Vec<u8>>> {
    let mut header = [0_u8; 4];
    match reader.read(&mut header[..1])? {
        0 => return Ok(None),
        1 => {}
        _ => unreachable!("reading a one-byte slice cannot return more than one byte"),
    }
    reader.read_exact(&mut header[1..])?;

    let length = u32::from_be_bytes(header) as usize;
    if length == 0 {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "empty QOrchestrator frame"));
    }
    if length > MAX_FRAME_BYTES {
        return Err(io::Error::new(io::ErrorKind::InvalidData, format!("QOrchestrator frame exceeds {MAX_FRAME_BYTES} bytes")));
    }

    let mut payload = vec![0_u8; length];
    reader.read_exact(&mut payload)?;
    Ok(Some(payload))
}

/// Write one frame with the BEAM-compatible four-byte big-endian length prefix.
pub fn write_frame<W: Write>(writer: &mut W, payload: &[u8]) -> io::Result<()> {
    if payload.is_empty() {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "cannot write an empty QOrchestrator frame"));
    }
    if payload.len() > MAX_FRAME_BYTES || payload.len() > u32::MAX as usize {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, format!("QOrchestrator frame exceeds {MAX_FRAME_BYTES} bytes")));
    }
    writer.write_all(&(payload.len() as u32).to_be_bytes())?;
    writer.write_all(payload)?;
    writer.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frame_round_trips_with_big_endian_length_prefix() {
        let payload = [0x00, 0x01, 0xfe, 0xff];
        let mut bytes = Vec::new();
        write_frame(&mut bytes, &payload).unwrap();
        assert_eq!(&bytes[..4], &4_u32.to_be_bytes());
        assert_eq!(read_frame(&mut bytes.as_slice()).unwrap(), Some(payload.to_vec()));
    }

    #[test]
    fn clean_eof_is_not_a_truncated_frame() {
        assert_eq!(read_frame(&mut &[][..]).unwrap(), None);
    }

    #[test]
    fn rejects_truncated_header() {
        let error = read_frame(&mut &[0, 0][..]).unwrap_err();
        assert_eq!(error.kind(), io::ErrorKind::UnexpectedEof);
    }

    #[test]
    fn rejects_truncated_payload() {
        let error = read_frame(&mut &[0, 0, 0, 4, 1, 2][..]).unwrap_err();
        assert_eq!(error.kind(), io::ErrorKind::UnexpectedEof);
    }

    #[test]
    fn rejects_empty_frame() {
        let error = read_frame(&mut &[0, 0, 0, 0][..]).unwrap_err();
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
    }

    #[test]
    fn rejects_oversized_frame_before_allocating_payload() {
        let header = (MAX_FRAME_BYTES as u32 + 1).to_be_bytes();
        let error = read_frame(&mut header.as_slice()).unwrap_err();
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
    }

    #[test]
    fn rejects_empty_and_oversized_writes() {
        let mut bytes = Vec::new();
        assert_eq!(write_frame(&mut bytes, &[]).unwrap_err().kind(), io::ErrorKind::InvalidInput);
        let oversized = vec![0_u8; MAX_FRAME_BYTES + 1];
        assert_eq!(write_frame(&mut bytes, &oversized).unwrap_err().kind(), io::ErrorKind::InvalidInput);
    }
}