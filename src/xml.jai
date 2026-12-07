// Mimics API of tinyxml2

TRACE :: false;

Document :: struct {
    root: Node;
}

Node_Kind :: enum {
    ELEMENT;
    TEXT;
}

Node :: union kind: Node_Kind {
    .ELEMENT,, element: *Element;
    .TEXT,, text: *Text;
}

node :: (element: *Element) -> Node {
    return .{
        kind = .ELEMENT,
        element = element,
    };
}

node :: (text: *Text) -> Node {
    return .{
        kind = .TEXT,
        text = text,
    };
}

node_print :: (using node: Node, sb: *String_Builder, level: int) {
    if #complete kind == {
        case .ELEMENT; element_print(element, sb, level);
        case .TEXT;    text_print(text, sb, level);
    }
}

Element :: struct {
    name: string;
    attributes_: Table(string, string);
    children: [..]Node;
}

Text :: struct {
    value: string;
}

element_print :: (using element: Element, sb: *String_Builder, level: int) {
    Attribute :: struct {
        name: string;
        value: string;
    }
    sorted_attributes: [..]Attribute;
    for value, name: element.attributes_ {
        array_add(*sorted_attributes, {name, value});
    }
    merge_sort(sorted_attributes, (a: Attribute, b: Attribute) -> int {
        return compare_strings(a.name, b.name);
    });

    append(sb, "<");
    append(sb, name);
    // for value, name: attributes {
    for sorted_attributes {
        using it;
        append(sb, " ");
        append(sb, name);
        append(sb, "=");
        append(sb, "\"");
        write_xml_escaped_string_into_builder(sb, value);
        append(sb, "\"");
    }
    if children.count == 0 {
        append(sb, "/>");
        return;
    }
    append(sb, ">");
    for child: children {
        node_print(child, sb, level + 1);
    }
    append(sb, "</");
    append(sb, name);
    append(sb, ">");
}

write_xml_escaped_string_into_builder :: (sb: *String_Builder, s: string) {
    for :utf8_iter s {
        // https://stackoverflow.com/a/1091955
        if it == {
        case "\""[0]; append(sb, "&quot;");
        case "&"[0];  append(sb, "&amp;");
        case "'"[0];  append(sb, "&apos;");
        case "<"[0];  append(sb, "&lt;");
        case ">"[0];  append(sb, "&gt;");
        case;         append(sb, character_utf32_to_utf8(it));
        }
    }
}

text_print :: (using text: Text, sb: *String_Builder, level: int) {
	write_xml_escaped_string_into_builder(sb, value);
}

new_element :: (doc: *Document, name: string) -> *Element {
	if TRACE {
		log("TRACE: new_element(name = %)", name);
	}
	element := New(Element);
	element.name = name;
	return element;
}

new_text :: (doc: *Document, value: string) -> *Text {
	if TRACE {
		log("TRACE: new_text(value = %)", value);
	}
	text := New(Text);
	text.value = value;
	return text;
}

insert_first_child :: (doc: *Document, child: Node) {
	if TRACE {
		log("TRACE: insert_first_child(child)");
	}
	doc.root = child;
}

to_string :: (using doc: Document) -> string {
	sb: String_Builder;
    node_print(root, *sb, 0);
	return builder_to_string(*sb);
}

set_attribute :: (element: *Element, name: string, value: string) {
	if TRACE {
		log("TRACE: set_attribute(name = %, value = %)", name, value);
	}
    existing_value := table_find_pointer(*element.attributes_, name);
    if existing_value {
        existing_value.* = value;
    } else {
        table_add(*element.attributes_, name, value);
    }
}

set_text :: (element: *Element, value: string) {
	if TRACE {
		log("TRACE: set_text(value = %)", value);
	}
    assert(element.children.count == 0, "Expected no children");
	text := New(Text);
	text.value = value;
	insert_end_child(element, node(text));
}

insert_end_child :: (using element: *Element, child: Node) {
	if TRACE {
		log("TRACE: insert_end_child(child)");
	}
	array_add(*children, child);
}

link_end_child :: (element: *Element, child: Node) {
	insert_end_child(element, child);
}
