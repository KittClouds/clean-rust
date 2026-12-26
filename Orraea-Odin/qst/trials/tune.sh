O=C:/orraea-odin-target/qst/tune
odin build trials/tune_v2.odin -file -o:speed -microarch:native -vet -warnings-as-errors -out:$O/tune.exe || exit 1
for p in 0 5 10 15 20 25 30 35 40 45; do $O/tune.exe $p > $O/$p.json & done; wait
for p in 0 5 10 15 20 25 30 35 40 45; do cat $O/$p.json; done
