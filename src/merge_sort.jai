// Stolen from fucking Wikipedia from https://en.wikipedia.org/wiki/Merge_sort

merge_sort :: inline (array: [] $T, f: (T, T) -> int) {
    temporary_array := NewArray(array.count, T,, allocator = temp);
    top_down_merge_sort(array, temporary_array, array.count, f);
}

#run {
    xs := int.[69, 420, 67, 80085, 1337];
    merge_sort(xs, (a: int, b: int) -> int {
        return a - b;
    });
    assert(array_equals(xs, .[67, 69, 420, 1337, 80085]));
}

#scope_file

top_down_merge_sort :: (a: []$T, b: []T, n: int, f: (T, T) -> int) {
    // Copy the entire array a into b initially
    copy_array(a, 0, n, b);
    // Recursively split and merge the array b into a
    top_down_split_merge(a, 0, n, b, f);
}

// Copy a section of the array a into array b (from begin to end - 1)
copy_array :: (a: []$T, begin: int, end: int, b: []T) {
    for k: begin..end-1 {
        b[k] = a[k];
    }
}

// Merge two sorted halves (from a) into a single sorted run (into b)
top_down_merge :: (a: []$T, begin: int, middle: int, end: int, b: []T, f: (T, T) -> int) {
    i := begin;
    j := middle;

    // Merge the two sorted runs into b
    for k: begin..end-1 {
        if i < middle && (j >= end || f(a[i], a[j]) <= 0) {
            b[k] = a[i]; // Take element from the left run
            i += 1;
        } else {
            b[k] = a[j]; // Take element from the right run
            j += 1;
        }
    }
}

// Split the array a into two halves, sort both halves into b,
// and merge the sorted halves back into a
top_down_split_merge :: (a: []$T, begin: int, end: int, b: []T, f: (T, T) -> int) {
    if end - begin <= 1 {
        return; // Base case: Run size is 1, so it's already sorted
    }

    middle := (begin + end) / 2;  // Find the midpoint to split the array

    // Recursively sort the left and right halves into b
    top_down_split_merge(b, begin, middle, a, f);
    top_down_split_merge(b, middle, end, a, f);

    // Merge the sorted halves back into a
    top_down_merge(b, begin, middle, end, a, f);
}
