time_taken :: ($code: Code) -> float64 #expand {
    begin := seconds_since_init();
    #insert code;
    return seconds_since_init() - begin;
}
