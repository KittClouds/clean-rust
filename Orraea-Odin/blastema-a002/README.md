# Blastema, second growth: the third feeling

[The first Blastema](../blastema) is a cell that carries two hunting programs and switches on the one its feelings call for. Its owner saw that it mixes up lies and change, and predicted: "Noise and environmental change require separate sensory mechanisms. One measures the reliability of observations. The other measures the stability of the underlying rule."

This package gives the cell a third feeling, for change. **It helps**, by 0.42 points over the same cell without it.

Open [demo/blastema.html](demo/blastema.html) to try it.

## The game and the feelings

One of sixteen lanes holds a hidden key. Every lane sees a small number on each tick, and some of what it sees is a lie. The key moves from time to time, and every 256 to 768 ticks the whole world changes. The cell is told none of this. Each contender carries at most twelve steps of program.

- **Taste** hears lies: how much all lanes see together.
- **Trust** hears lies and change alike: how much of its last answer the world bears out.
- **Moves**, the new one, hears change: how often the cell's own answers have gone to a new lane and stayed there for four ticks.

The first idea for a third feeling was another one: remember the loudest stranger and see whether the world backs it up. It does hear change, but it did not help. Counting the cell's own moves tells more about the pace. The table shows how much of the pace is still unknown when the cell knows its feelings.

| Feelings | Pace still unexplained |
| --- | --- |
| Taste and trust | 95% |
| with a fake third feeling | 91% |
| with the loudest stranger | 65% |
| with its own moves | 37% |

## Round one: it learned to dance

In the first Blastema's worlds a key moves on an exact beat, and training knew five paces: 10, 25, 50, 100 and 200 ticks. The new cell did better on lives like those it trained on, and worse on the final worlds, by 0.38 points.

It had learned the beat. Without lies it got 99.8% at a pace of 10 ticks. At 9 and 11 ticks it got 89.1% and 90.9%, no more than the cell without the feeling. It did not feel change, it counted to ten.

## Round two: no beat

So keys now stay for irregular times, and the 512 training worlds are drawn at random. The [plan](ROUND-TWO-PLAN.md) was written before any cell grew. All had the same number of tries, and the champions played once on 4,096 new lives.

| Contender | Right answers |
| --- | --- |
| Nemesis's best all-rounder, four steps | 86.57% |
| One program without feelings | 87.96% |
| One program, two feelings | 88.68% |
| One program, three feelings | 88.94% |
| The dancer from round one | 88.52% |
| Stem cell, two feelings | 88.87% |
| Stem cell with a fake third feeling | 88.85% |
| Stem cell with the loudest stranger | 88.85% |
| **Stem cell, three feelings** | **89.29%** |
| Cheat: stem cell that is told the pace | 89.59% |

- It beats the cell with two feelings by 0.42 points and its fake twin by 0.44, each about thirty standard errors. The fake one has the same bigger table and gains nothing.
- It wins 58% of what the cheat wins by being told the pace.
- It is not the luck of one climb. On the lives that choose the champions, the worst of its six climbs is ahead of the best of the eighteen without it, with the fake one or with the stranger.
- A single program gains from the feeling too, 0.26 points.

What changed inside, for a hidden pattern:

| Lies | Key moves about every | Quick program on, two feelings | three feelings | Right, two feelings | three feelings |
| --- | --- | --- | --- | --- | --- |
| 0% | 10 ticks | 0.4% | 84% | 90.2% | 96.4% |
| 0% | 25 ticks | 0.4% | 4% | 96.0% | 96.0% |
| 25% | 10 ticks | 40% | 65% | 74.3% | 78.7% |
| 25% | 200 ticks | 78% | 70% | 97.5% | 97.8% |

The first row also settles a question the first Blastema left open. The cell with two feelings has now trained in worlds without lies and still gets 90%. It was the feeling that was missing, not the lesson.

## Limits

- The gain lies mostly where keys move fast, at paces around 9 ticks. In 39 of the 64 worlds the new cell is ahead, in 25 behind. The largest loss is 1.5 points, with 37% lies and a pace of 45.
- With 25% lies the quick program is still on slightly more in the slowest world than in the fastest. The wrong way round has become level, not right.
- On an exact beat faster than 10 ticks and without lies, the feeling does not help.
- The feeling counts the cell's own moves. If the cell is lost, as with 35% lies, it feels little.
- The kind of feeling was picked after looking at several, on training lives. The final lives were not touched for that.
- The contenders were climbed, not searched to the end. Only small games on a computer. One author, an AI, checked its own work.

## Files

- `src/world.odin`: the lives, with and without a beat. `src/stem.odin`: the cell, once plainly and once for 32 lives at a time.
- `cli/`: the climb, the judge and the look inside. The first argument is the round.
- `genomes/`: the champions of round two as plain numbers. `receipts/`: every climb and every result; `receipts/round-one/` has the same for round one, with its cells.
- `oracles/`: a replay in Python and one of the page. `trials/`: planted faults.

`build-blastema-a002.ps1` builds and checks everything. With `-VerifyManifest` it only compares the files.
