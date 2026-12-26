# lst-a003 · settings compared on development streams

Written by `trials/settings.py`. Seeds 10001 to 10200 at 5% and 10% wrong labels, so 400 streams per scenario. The held-out results use other seeds. *Unchanged %*, wrong wakes and wrong local freezes cover all scenarios except LIFECYCLE.

| variant | 1 of 16: learned | changed % | 4 of 16: learned | rare: learned | masked: learned | unchanged % | stationary: false local melts | stationary: whole melts | wrong wakes | wrong local freezes | ABA: first 64 ticks back % |
|---|---|---|---|---|---|---|---|---|---|---|---|
| as built | 395 | 93.7 | 397 | 373 | 394 | 98.96 | 27 | 235 | 466 | 1 | 77.8 |
| right label clears 2 | 395 | 93.4 | 397 | 377 | 394 | 98.96 | 25 | 229 | 470 | 1 | 77.7 |
| right label clears all (4 in a row) | 395 | 93.3 | 397 | 377 | 393 | 98.96 | 25 | 229 | 476 | 1 | 77.7 |
| 3 in a row | 391 | 95.1 | 394 | 381 | 389 | 98.95 | 374 | 205 | 450 | 1 | 76.8 |
| suspect at 3 | 391 | 95.2 | 394 | 380 | 389 | 98.95 | 399 | 205 | 451 | 1 | 77.0 |
| suspect at 5 | 395 | 92.4 | 397 | 366 | 395 | 98.94 | 1 | 235 | 472 | 2 | 77.9 |
| refreeze at 2 | 395 | 93.7 | 397 | 370 | 394 | 98.96 | 27 | 236 | 534 | 63 | 77.9 |
| refreeze at 3 | 395 | 93.7 | 397 | 374 | 394 | 98.96 | 27 | 236 | 506 | 8 | 77.9 |
| whole melt from 3 addresses | 394 | 93.7 | 395 | 369 | 394 | 98.94 | 25 | 257 | 549 | 1 | 78.2 |
| whole melt from 5 addresses | 397 | 93.8 | 398 | 378 | 396 | 99.01 | 28 | 192 | 363 | 0 | 76.6 |
| whole melt from 6 addresses | 398 | 94.0 | 399 | 389 | 398 | 99.13 | 31 | 103 | 265 | 0 | 73.9 |
| quarantine from 1 | 395 | 93.6 | 398 | 368 | 394 | 98.97 | 27 | 236 | 816 | 0 | 78.1 |
| quarantine from 3 | 395 | 93.6 | 398 | 374 | 394 | 98.96 | 27 | 237 | 556 | 0 | 78.0 |
| narrow alarm clears the sums | 395 | 93.7 | 397 | 371 | 394 | 98.99 | 27 | 223 | 447 | 1 | 77.0 |
| suspects count as normal errors | 395 | 93.8 | 397 | 374 | 394 | 98.96 | 27 | 242 | 460 | 1 | 77.8 |
