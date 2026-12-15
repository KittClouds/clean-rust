"""Run only the repaired context and test-harness versions from slots 1 and 2."""

import argparse

import run_public_matrix as matrix


REPAIRED = {
    1: ("e6900fe7c46fc34a22492dc0c9bae9e9", "attempt-2",
        "f481da49e5c9b39a75c35749b0be0cf7b41fff9d80540b857bab6c4073a06eb3", "multi_source.rs"),
    2: ("fb724b76bfb976ddaccdbd92ad9fd1d7", "attempt-3",
        "dc08117a1b27a1d3036ffdbb5c9fda5e64fd10d1dfb31659bcd05315101ba609", "game_library.rs"),
}


if __name__ == "__main__":
    original_inputs = matrix.task_inputs
    matrix.TASK_PLANS = tuple(REPAIRED.get(slot, plan)
                              for slot, plan in enumerate(matrix.TASK_PLANS))
    matrix.task_inputs = lambda: (task for task in original_inputs() if task[0] in REPAIRED)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id")
    parser.add_argument("copies", nargs=2)
    matrix.main(parser.parse_args())
