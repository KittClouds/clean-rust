# angelia-a001

Teleportation and superdense coding, the two classics of a shared entangled pair, in exact whole numbers.

**To see them, open `demo/angelia.html` in a browser.** Paint a picture and send it. In one trick a thief catches every qubit on the way and
holds pure noise. In the other your picture vanishes, your friend holds a scramble, and your note makes it whole.

This is ordinary computing that follows the quantum rules exactly. No quantum hardware, no speedup, nothing faster than light.
Status: `proposed` / `HOLD`. Checked by AI only. No heap use, no floating point, no division in `src/`.

## The two tricks

You and a friend share a pair beforehand.

| | You send | Your friend gets |
| --- | --- | --- |
| Superdense coding | one qubit | two bits |
| Teleportation | two bits | one qubit |

They are the same three moves in another order: share a pair, turn one half in one of four ways, ask the pair which of the four it was.

## Results

All values are exact, not from random trials.

- **Every message arrives.** Teleporting one half of a fully entangled pair covers every possible message at once. 2,000 random entangled
  messages arrive too, after each of the four notes.
- **Nothing arrives early.** Until the note comes, the friend's qubit is pure luck in every direction. The note says nothing about the message, and
  the sender keeps no copy.
- **The thief gets nothing.** The travelling qubit looks the same for all four messages. Looking at it, in any of 26 directions, leaves the friend right
  only half the time.
- **Both break at the same point.** A pair can be hurt in four ways: nothing, X, Z, both. For all 969 mixtures in sixteenths, both tricks make
  exactly the errors of the pair, in the same shares. Without a pair the best is 2/3 for teleportation and 1/2 for the two bits. A worn pair beats
  both exactly when one of the four has more than half the weight.
- **Merging two worn pairs** into one better pair turns at that same half. Below it, no merged pair gets above it.
- **Half a note is worth nothing extra.** With one of the two bits the friend reaches 2/3 on average, as good as no pair at all.
- **A turn sent ahead.** Do a T turn on the friend's half before there is a message. After teleportation it has happened to the message, and
  the repair needs no T. Without the note it is right one time in four. Synodia's engine cannot hold a T; this one can.
- **The note can travel in one qubit**, by superdense coding. Teleportation then uses two pairs and one sent qubit to move one qubit, so nothing is won.

Timings are in `receipts/timing.json`.

## Use

```odin
s: an.State
an.start(&s, 3)
an.spell(&s, 0, {1, 3, 0, 0})        // the message
an.share(&s, 1, 2)                   // the pair
an.teleport(&s, 0, 1, 2, note)       // for a given note, 0 to 3; its chance 1/4 stays in the state

errors := an.teleport_errors({9, 4, 2, 1})   // over a worn pair
better := an.merge({9, 4, 2, 1})
```

```powershell
powershell -ExecutionPolicy Bypass -File build-angelia.ps1
```

## Limits

- At most 6 qubits, and only turns by whole eighths of a circle and what follows from them.
- Worn means one of four faults, mixed. Other damage, such as a qubit fading to |0>, is not covered.
- The merging result is for pairs whose three faults are equally likely.
- The library follows a chosen note. It draws no random ones; the page does that itself.
- The limits without a pair were tried with 26 directions. The short proof for all strategies is in `GATES.md`.

All of this is known physics: Bennett and Wiesner; Bennett, Brassard, Crepeau, Jozsa, Peres and Wootters; Horodecki; Gottesman and Chuang. Quoted from
memory, nothing was looked up.
