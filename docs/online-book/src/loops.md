# Loops: Repeating Work

A loop repeats a block of code. Use one when a task must be performed for several values, while a condition remains true, or until the program reaches an explicit stopping point. YLang provides while, C-style for, and loop().

## while: repeat while a condition is true

A while loop checks its condition before every iteration. If the condition is false at the beginning, the body does not run.

~~~ylang
fn int main() {
    mut count: int = 0;

    while (count < 3) {
        print(count);
        count++;
    }
    return 0;
}
~~~

Trace the values:

| Check | count before body | Action |
|---|---:|---|
| 1 | 0 | print 0, then increment |
| 2 | 1 | print 1, then increment |
| 3 | 2 | print 2, then increment |
| 4 | 3 | condition is false; stop |

The increment is essential. If count never changed, count < 3 would remain true and the loop would not finish. This is an infinite loop caused by a condition that never becomes false.

## for: keep loop control together

Use a C-style for loop when initialization, continuation condition, and update belong together.

~~~ylang
fn int main() {
    for (mut index: int = 0; index < 4; index++) {
        print(index);
    }
    return 0;
}
~~~

The header has three parts separated by semicolons:

1. Initialization runs once before the first condition check.
2. The condition is checked before each iteration.
3. The update runs after the body completes and before the next condition check.

For the example, index begins at 0, the body runs while index < 4, and index++ advances it. The values printed are 0, 1, 2, and 3.

The loop variable is declared in the initializer and is intended to control this loop. Prefer a while loop when the update is not a simple step or when the stopping rule is easier to understand separately.

## loop(): repeat until explicitly stopped

Use loop() when the body should continue without a condition in its header. It must reach a break statement on the paths that are expected to finish.

~~~ylang
fn int main() {
    mut attempts: int = 0;

    loop() {
        attempts++;
        print(attempts);

        if (attempts == 3) {
            break;
        }
    }
    return 0;
}
~~~

Without a reachable break, loop() continues indefinitely. Use this form only when that behavior is intentional.

## break: leave the nearest loop

The break statement exits the nearest enclosing loop immediately. Execution continues with the first statement after that loop.

~~~ylang
fn int main() {
    for (mut value: int = 1; value <= 5; value++) {
        if (value == 4) {
            break;
        }
        print(value);
    }
    print("Finished");
    return 0;
}
~~~

The program prints 1, 2, and 3, then leaves the loop when value becomes 4. The print after the loop still runs.

## continue: skip to the next iteration

The continue statement skips the remaining statements in the current iteration and proceeds to the next loop cycle.

~~~ylang
fn int main() {
    for (mut value: int = 1; value <= 5; value++) {
        if (value == 3) {
            continue;
        }
        print(value);
    }
    return 0;
}
~~~

The output is 1, 2, 4, 5. In a for loop, the update expression still runs after continue, before the next condition check. In a while loop, make sure the statements that advance the loop state are not accidentally skipped; otherwise the loop may never finish.

## Choose the loop that matches the problem

| Situation | Useful form |
|---|---|
| Repeat while a condition remains true | while |
| Count through a range with a regular update | for |
| Keep running until an explicit break | loop() |
| Stop the current loop early | break |
| Skip the rest of one iteration | continue |

Do not choose a loop only because it is shorter. Choose the form that makes the stopping rule and progress easiest to verify.

## Common loop errors

- **No progress:** the values used by the condition never change.
- **Wrong boundary:** decide whether the final value should be included; compare < with <= carefully.
- **Off-by-one errors:** trace the first and last iteration before trusting a range.
- **Accidental skip:** continue may skip an update placed inside a while body.
- **Unreachable break:** loop() has no path to its stopping statement.
- **Changing the wrong variable:** check that the update changes the same state used by the condition.

## Integrated exercise: sum the even numbers

Write a program that calculates the sum of all even integers from 2 through 20.

Requirements:

1. Declare a mutable integer for the current value, starting at 2.
2. Declare a mutable integer for the running total, starting at 0.
3. Use a while loop to process the values through 20, inclusive.
4. Add the current value to the total on each iteration.
5. Advance the current value by 2.
6. Print the final total after the loop.

Acceptance criteria:

- The program uses explicit types.
- The loop terminates.
- The final total is 110.
- Explain why the condition must include 20.
- Change the starting value to 1 and adapt the loop so it still adds only even values; explain the change.

## Summary

- while checks its condition before every iteration.
- for groups initialization, condition, and update in one header.
- loop() repeats until a reachable break exits it.
- break exits the nearest loop; continue skips the rest of the current iteration.
- A correct loop must make progress toward its stopping condition.

Continue with [Conditions and Boolean Logic](conditions.md) to build the decisions used in loop conditions.
