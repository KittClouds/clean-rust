# GE-03I supervisor control erratum R01

This is an append-only correction to the first resource assessment. The earlier 128 MiB probe requested one large byte array and reported a 325,513,216-byte peak before `OutOfMemoryException`. That peak alone was treated as evidence that the Job Object cap had failed.

A bounded positive control then requested 64 separate 4 MiB arrays, touching each page. Under the same 128 MiB configured Job Object limit, it successfully allocated 71,303,168 bytes beyond process startup and then received `OutOfMemoryException`; it did not complete the 256 MiB request. Windows reported a 134,856,704-byte peak, 638,976 bytes above the configured limit. The cap path is exercised at this small scale, with that accounting excess explicitly retained.

This does not qualify the full 3.5 GiB build limit or the 4 GiB aggregate experiment ceiling. GE-03I remains blocked before Cargo because G: has only 0.915 GiB free. No change to the failed a001 Library run, the 286/286 source-reference result, or the no-production boundary is implied.
