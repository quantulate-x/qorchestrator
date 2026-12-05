use capnp::message::ReaderOptions;
use capnp::schema_capnp::{code_generator_request, field, node, type_};
use std::collections::HashMap;
use std::error::Error;
use std::fs;
use std::io::{self, Read};
use std::path::{Component, Path, PathBuf};

const MAX_REQUEST_BYTES: u64 = 64 * 1024 * 1024;

#[derive(Debug)]
struct TypeInfo {
    id: u64,
    name: String,
    kind: &'static str,
    layout: Option<StructLayout>,
    enumerants: Vec<EnumValue>,
}

#[derive(Debug)]
struct EnumValue {
    name: String,
    code_order: u16,
}

#[derive(Debug)]
struct StructLayout {
    data_words: u16,
    pointer_count: u16,
    discriminant_count: u16,
    discriminant_offset: u32,
    fields: Vec<FieldInfo>,
}

#[derive(Debug)]
struct FieldInfo {
    name: String,
    code_order: u16,
    discriminant: u16,
    kind: &'static str,
    offset: Option<u32>,
    value_type: Option<&'static str>,
}

fn main() {
    if let Err(error) = run() {
        eprintln!("capnpc-elixir: {error}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), Box<dyn Error>> {
    let mut input = Vec::new();
    io::stdin()
        .take(MAX_REQUEST_BYTES + 1)
        .read_to_end(&mut input)?;

    if input.len() as u64 > MAX_REQUEST_BYTES {
        return Err("CodeGeneratorRequest exceeds 64 MiB".into());
    }

    let mut cursor = io::Cursor::new(input);
    let message = capnp::serialize::read_message(&mut cursor, ReaderOptions::new())?;
    let request = message.get_root::<code_generator_request::Reader>()?;
    let nodes = request.get_nodes()?;
    let all_nodes = nodes.iter().collect::<Vec<_>>();
    let parent_by_id = all_nodes
        .iter()
        .map(|schema_node| (schema_node.get_id(), schema_node.get_scope_id()))
        .collect::<HashMap<_, _>>();

    for requested_file in request.get_requested_files()? {
        let file_id = requested_file.get_id();
        let filename = requested_file.get_filename()?.to_str()?.to_owned();
        let output_path = generated_path(&filename)?;

        let mut types = Vec::new();
        for schema_node in &all_nodes {
            if !belongs_to_file(schema_node.get_scope_id(), file_id, &parent_by_id) {
                continue;
            }

            let (kind, layout, enumerants) = match schema_node.which()? {
                node::Struct(structure) => {
                    ("struct", Some(read_struct_layout(structure)?), Vec::new())
                }
                node::Enum(enumeration) => {
                    ("enum", None, read_enum_values(enumeration)?)
                }
                node::Interface(_) => ("interface", None, Vec::new()),
                node::Const(_) => ("const", None, Vec::new()),
                node::Annotation(_) => ("annotation", None, Vec::new()),
                node::File(()) => continue,
            };

            let name = schema_node.get_display_name()?.to_str()?.to_owned();
            types.push(TypeInfo {
                id: schema_node.get_id(),
                name,
                kind,
                layout,
                enumerants,
            });
        }

        types.sort_by(|left, right| left.id.cmp(&right.id));
        let source = render_module(&filename, file_id, &types);
        if let Some(parent) = output_path.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(output_path, source)?;
    }

    Ok(())
}

fn belongs_to_file(
    scope_id: u64,
    file_id: u64,
    parent_by_id: &HashMap<u64, u64>,
) -> bool {
    let mut current = scope_id;

    for _ in 0..=parent_by_id.len() {
        if current == file_id {
            return true;
        }

        match parent_by_id.get(&current) {
            Some(parent_id) => current = *parent_id,
            None => return false,
        }
    }

    false
}

fn read_enum_values(
    enumeration: node::enum_::Reader<'_>,
) -> Result<Vec<EnumValue>, Box<dyn Error>> {
    let mut values = Vec::new();

    for enumerant in enumeration.get_enumerants()? {
        values.push(EnumValue {
            name: enumerant.get_name()?.to_str()?.to_owned(),
            code_order: enumerant.get_code_order(),
        });
    }

    values.sort_by_key(|value| value.code_order);
    Ok(values)
}

fn read_struct_layout(structure: node::struct_::Reader<'_>) -> Result<StructLayout, Box<dyn Error>> {
    let mut fields = Vec::new();

    for field_reader in structure.get_fields()? {
        let (kind, offset, value_type) = match field_reader.which()? {
            field::Slot(slot) => (
                "slot",
                Some(slot.get_offset()),
                Some(type_name(slot.get_type()?.which()?)),
            ),
            field::Group(_) => ("group", None, None),
        };

        fields.push(FieldInfo {
            name: field_reader.get_name()?.to_str()?.to_owned(),
            code_order: field_reader.get_code_order(),
            discriminant: field_reader.get_discriminant_value(),
            kind,
            offset,
            value_type,
        });
    }

    fields.sort_by_key(|field| field.code_order);

    Ok(StructLayout {
        data_words: structure.get_data_word_count(),
        pointer_count: structure.get_pointer_count(),
        discriminant_count: structure.get_discriminant_count(),
        discriminant_offset: structure.get_discriminant_offset(),
        fields,
    })
}

fn type_name(value: type_::WhichReader<'_>) -> &'static str {
    match value {
        type_::Void(()) => "void",
        type_::Bool(()) => "bool",
        type_::Int8(()) => "int8",
        type_::Int16(()) => "int16",
        type_::Int32(()) => "int32",
        type_::Int64(()) => "int64",
        type_::Uint8(()) => "uint8",
        type_::Uint16(()) => "uint16",
        type_::Uint32(()) => "uint32",
        type_::Uint64(()) => "uint64",
        type_::Float32(()) => "float32",
        type_::Float64(()) => "float64",
        type_::Text(()) => "text",
        type_::Data(()) => "data",
        type_::List(_) => "list",
        type_::Enum(_) => "enum",
        type_::Struct(_) => "struct",
        type_::Interface(_) => "interface",
        type_::AnyPointer(_) => "any_pointer",
    }
}

fn generated_path(filename: &str) -> Result<PathBuf, Box<dyn Error>> {
    let input = Path::new(filename);
    if input.is_absolute()
        || input.components().any(|component| {
            matches!(
                component,
                Component::ParentDir | Component::RootDir | Component::Prefix(_)
            )
        })
    {
        return Err(format!("unsafe schema filename in compiler request: {filename}").into());
    }

    let mut output = input.to_path_buf();
    output.set_extension("ex");
    Ok(output)
}

fn render_module(filename: &str, file_id: u64, types: &[TypeInfo]) -> String {
    let stem = Path::new(filename)
        .file_stem()
        .and_then(|value| value.to_str())
        .unwrap_or("Schema");
    let module_name = pascal_case(stem);

    let mut output = String::new();
    output.push_str("# Generated by capnpc-elixir. Do not edit.\n");
    output.push_str("defmodule QOrchestrator.Capnp.Generated.");
    output.push_str(&module_name);
    output.push_str(" do\n");
    output.push_str("  @moduledoc false\n");
    output.push_str("  @schema_file ");
    output.push_str(&elixir_string(filename));
    output.push('\n');
    output.push_str(&format!("  @schema_id 0x{file_id:016x}\n"));
    output.push_str("  @types [\n");

    for schema_type in types {
        output.push_str(&format!(
            "    %{{id: 0x{:016x}, name: {}, kind: :{}, layout: ",
            schema_type.id,
            elixir_string(&schema_type.name),
            schema_type.kind
        ));

        if let Some(layout) = &schema_type.layout {
            output.push_str(&format!(
                "%{{data_words: {}, pointer_count: {}, discriminant_count: {}, discriminant_offset: {}, fields: [",
                layout.data_words,
                layout.pointer_count,
                layout.discriminant_count,
                layout.discriminant_offset
            ));

            for field in &layout.fields {
                output.push_str(&format!(
                    "%{{name: {}, code_order: {}, discriminant: {}, kind: :{}, offset: {}, value_type: {}}}, ",
                    elixir_string(&field.name),
                    field.code_order,
                    field.discriminant,
                    field.kind,
                    optional_number(field.offset),
                    optional_atom(field.value_type)
                ));
            }

            output.push_str("]}");
        } else {
            output.push_str("nil");
        }

        output.push_str(", enumerants: [");
        for enumerant in &schema_type.enumerants {
            output.push_str(&format!(
                "%{{name: {}, code_order: {}}}, ",
                elixir_string(&enumerant.name),
                enumerant.code_order
            ));
        }
        output.push_str("]},\n");
    }

    output.push_str("  ]\n");
    output.push_str("  def schema_file, do: @schema_file\n");
    output.push_str("  def schema_id, do: @schema_id\n");
    output.push_str("  def types, do: @types\n");
    output.push_str("end\n");
    output
}

fn optional_number(value: Option<u32>) -> String {
    value.map_or_else(|| "nil".to_owned(), |number| number.to_string())
}

fn optional_atom(value: Option<&str>) -> String {
    value.map_or_else(|| "nil".to_owned(), |name| format!(":{name}"))
}

fn elixir_string(value: &str) -> String {
    let escaped = value
        .replace('\\', "\\\\")
        .replace('"', "\\\"")
        .replace('\n', "\\n")
        .replace('\r', "\\r");
    format!("\"{escaped}\"")
}

fn pascal_case(value: &str) -> String {
    let mut output = String::new();
    let mut uppercase_next = true;

    for character in value.chars() {
        if !character.is_ascii_alphanumeric() {
            uppercase_next = true;
            continue;
        }

        if uppercase_next {
            output.extend(character.to_uppercase());
            uppercase_next = false;
        } else {
            output.push(character);
        }
    }

    if output.is_empty() {
        "Schema".to_owned()
    } else {
        output
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn output_path_changes_extension_and_preserves_relative_directory() {
        assert_eq!(
            generated_path("schemas/qci.capnp").unwrap(),
            PathBuf::from("schemas/qci.ex")
        );
    }

    #[test]
    fn output_path_rejects_parent_traversal() {
        assert!(generated_path("../outside.capnp").is_err());
        assert!(generated_path("/absolute/schema.capnp").is_err());
    }

    #[test]
    fn module_name_is_deterministic() {
        assert_eq!(pascal_case("qci-schema"), "QciSchema");
        assert_eq!(pascal_case("job"), "Job");
    }

    #[test]
    fn generated_metadata_contains_struct_layout_fields_and_enumerants() {
        let types = [
            TypeInfo {
                id: 0xabcd,
                name: "Circuit".to_owned(),
                kind: "struct",
                enumerants: Vec::new(),
                layout: Some(StructLayout {
                    data_words: 2,
                    pointer_count: 1,
                    discriminant_count: 1,
                    discriminant_offset: 0,
                    fields: vec![FieldInfo {
                        name: "numQubits".to_owned(),
                        code_order: 0,
                        discriminant: u16::MAX,
                        kind: "slot",
                        offset: Some(3),
                        value_type: Some("uint32"),
                    }],
                }),
            },
            TypeInfo {
                id: 0xbcde,
                name: "JobState".to_owned(),
                kind: "enum",
                layout: None,
                enumerants: vec![EnumValue {
                    name: "queued".to_owned(),
                    code_order: 0,
                }],
            },
        ];

        let source = render_module("schemas/qci.capnp", 0x1234, &types);

        assert!(source.contains("defmodule QOrchestrator.Capnp.Generated.Qci"));
        assert!(source.contains("data_words: 2"));
        assert!(source.contains("pointer_count: 1"));
        assert!(source.contains("name: \"numQubits\""));
        assert!(source.contains("offset: 3"));
        assert!(source.contains("value_type: :uint32"));
        assert!(source.contains("name: \"queued\", code_order: 0"));
    }
}
}
