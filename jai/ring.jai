Ring :: struct(Item: Type) {
    items: [..]Item;
    begin: int;
    count: int;
}

ring_reset_to_capacity :: (using ring: *Ring, capacity: int) {
    begin = 0;
    count = 0;
    array_resize(*items, capacity, initialize = false);
}

ring_add :: (using ring: *Ring, item: ring.Item) {
    if items.count <= 0 return;
    items[(begin + count)%items.count] = item;
    if count < items.count {
        count += 1;
    } else {
        begin += 1;
    }
}

ring_to_array :: (using ring: Ring) -> []ring.Item {
    result: [..]Item;
    i := 0;
    while i < count {
        array_add(*result, items[(begin + i)%items.count]);
        i += 1;
    }
    return result;
}

for_expansion :: (using ring: *$T/Ring, body: Code, flags: For_Flags) #expand {
    REVERSE :: cast(bool) (flags & .REVERSE);
    for <=REVERSE i: 0..ring.count-1 {
        #if flags & .POINTER {
            `it := *items[(begin + i)%items.count];
        } else {
            `it := items[(begin + i)%items.count];
        }
        `it_index := i;
        #insert body;
    }
}

#run {
    #import "Basic";

    ring: Ring(int);

    ring_reset_to_capacity(*ring, 10);
    for x: 1..10 ring_add(*ring, x);
    assert(array_equals(ring_to_array(ring), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]));

    ring_reset_to_capacity(*ring, 5);
    for x: 1..10 ring_add(*ring, x);
    assert(array_equals(ring_to_array(ring), [6, 7, 8, 9, 10]));
}
