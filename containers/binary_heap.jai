// binary tree with smallest node at root. backed by an array, where the indices
// of the array correspond to the tree like so:
//                 0
//          1             2
//      3       4     5       6
//    7   8   9  10 11 12   13  14
// ...
// a heap is not completely sorted. for min heap, the only guarantee is parent <= child.
// value of heap:
// - min or max always available
// - fast insert and pop
// - tightly packed / cache-friendly

min_heap_add :: (heap: *[..]$T, value: T) -> int {
    child := heap_add(heap, value);
    return heap_bubble_up(heap, child, value, true);
}

max_heap_add :: (heap: *[..]$T, value: T) -> int {
    child := heap_add(heap, value);
    return heap_bubble_up(heap, child, value, false);
}

min_heap_pop :: (heap: *[..]$T) -> T {
    top := heap.*[0]; // abc crash if empty
    heap_sift_down(heap, 0, true);
    return top;
}

max_heap_pop :: (heap: *[..]$T) -> T {
    top := heap.*[0]; // abc crash if empty
    heap_sift_down(heap, 0, false);
    return top;   
}

#scope_file

heap_add :: inline (heap: *[..]$T, value: T) -> int {
    child := heap.count;
    if heap.count < heap.allocated {
        heap.count += 1;
    } else {
        array_add(heap);
    }
    return child;
}

heap_bubble_up :: inline (heap: *[..]$T, i: int, value: T, $is_min_heap: bool) -> int #no_abc {
    child := i;
    while child != 0 {
        parent := (child - 1) / 2;
        bubble := #ifx is_min_heap 
            then heap.*[parent] > value 
            else heap.*[parent] < value;
        if bubble {
            heap.*[child] = heap.*[parent];
            child = parent;
        } else break;
    }
    heap.*[child] = value;
    return child;
}

heap_sift_down :: inline (heap: *[..]$T, i: int, $is_min_heap: bool) #no_abc {
    hole := i;
    while true {
        child_left  := hole * 2 + 1; 
        child_right := hole * 2 + 2;
        
        if child_right >= heap.count {
            break;
        }

        // this version is ~1.5x slower because of branching -> branch misprediction.
        // (also it is not metaprogrammed so don't uncomment without editing)
        // next := ifx heap.*[child_left] < heap.*[child_right] then child_left else child_right;

        next := #ifx is_min_heap 
            then child_left + cast(int) (heap.*[child_right] < heap.*[child_left]) 
            else child_left + cast(int) (heap.*[child_right] > heap.*[child_left]);

        // as long as the above line is branchless, and as long as size_of(T) > 8,
        // early-exiting is a sizable optimization compared to bubbling up at the end. 
        // it's only very slightly slower for 4-8 byte values (by a few nanoseconds).
        early_exit := #ifx is_min_heap 
            then heap.*[heap.count-1] < heap.*[next] 
            else heap.*[heap.count-1] > heap.*[next];

        if early_exit {
            break;
        }

        heap.*[hole] = heap.*[next];
        hole = next;
    }

    heap.*[hole] = heap.*[heap.count-1];
    heap.count -= 1;
}
