Option :: struct(T: Type)  {
    is_some: bool;
    unwrap: T;
}

Some :: (value: $T) -> Option(T) {
    return .{
        is_some = true,
        unwrap = value,
    };
}

// None is just .{}
