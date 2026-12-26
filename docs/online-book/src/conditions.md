# Conditions and Boolean Logic

Programs make decisions from data. A condition answers a question, and its result determines which block runs. This chapter focuses on boolean expressions and branch selection; loops and switch are separate subjects.

## Conditions have the bool type

A YLang condition must evaluate to bool: either true or false.

~~~ylang
fn int main() {
    let temperature: int = 24;
    let is_warm: bool = temperature >= 20;

    if (is_warm) {
        print("It is warm");
    } else {
        print("It is cool");
    }
    return 0;
}
~~~

First, temperature stores 24. The comparison temperature >= 20 produces a bool. That result is stored in is_warm. The if block runs when it is true; otherwise the else block runs. YLang does not use an integer such as 1 as a substitute for a bool condition.

## Comparison operators

| Operator | Meaning | Example |
|---|---|---|
| == | equal to | score == 100 |
| != | not equal to | score != 0 |
| < | less than | score < 50 |
| <= | less than or equal to | score <= 50 |
| > | greater than | score > 50 |
| >= | greater than or equal to | score >= 50 |

Do not confuse assignment with comparison: a single equals sign assigns a value, while == compares two values and produces bool.

~~~ylang
fn int main() {
    let score: int = 75;
    print(score >= 50); // true
    print(score == 100); // false
    print(score != 0); // true
    return 0;
}
~~~

Use compatible operand types. YLang does not silently convert unrelated values to make a comparison valid.

## Choose a path with if and else

~~~text
if (boolean_expression) {
    statements_when_true
} else {
    statements_when_false
}
~~~

The condition is evaluated once, and only one branch is selected.

~~~ylang
fn int main() {
    let account_balance: int = 30;
    let item_price: int = 25;

    if (account_balance >= item_price) {
        print("Purchase accepted");
    } else {
        print("Not enough money");
    }
    return 0;
}
~~~

The braces delimit each branch. An else block is optional. If the condition is false and there is no else, execution continues after the if statement.

## Handle several alternatives with else if

YLang checks an if / else if chain from top to bottom and runs the first branch whose condition is true.

~~~ylang
fn int main() {
    let score: int = 82;

    if (score >= 90) {
        print("Excellent");
    } else if (score >= 70) {
        print("Good");
    } else if (score >= 50) {
        print("Passed");
    } else {
        print("Try again");
    }
    return 0;
}
~~~

Order matters. A score of 82 also satisfies score >= 50, but that later condition is never reached because score >= 70 was already true. Put the most specific or highest-priority rule first.

## Combine conditions with boolean operators

| Operator | Meaning | When the result is true |
|---|---|---|
| && or and | AND | both operands are true |
| || or or | OR | at least one operand is true |
| ! | NOT | the operand is false |

The word forms and and or are aliases for && and ||. Pick one style and use it consistently.

~~~ylang
fn int main() {
    let age: int = 20;
    let has_ticket: bool = true;

    if (age >= 18 && has_ticket) {
        print("Entry allowed");
    } else {
        print("Entry denied");
    }
    return 0;
}
~~~

AND requires both expressions to be true. OR requires only one. NOT reverses a bool:

~~~ylang
let is_weekend: bool = false;
let is_holiday: bool = true;
if (is_weekend || is_holiday) {
    print("No classes today");
}

let is_locked: bool = false;
if (!is_locked) {
    print("The door can open");
}
~~~

Use parentheses to make a compound rule explicit:

~~~ylang
if ((age >= 18 && has_ticket) || is_guest) {
    print("Entry allowed");
}
~~~

## Short-circuit evaluation

The && and || operators use short-circuit evaluation:

- With A && B, if A is false, YLang already knows the result is false and skips B.
- With A || B, if A is true, YLang already knows the result is true and skips B.

This matters when the right-hand expression calls a function or performs an operation with side effects. Do not depend on that expression running unless the left-hand result requires it.

## Make complex rules readable

A long condition can be correct but difficult to review. Give meaningful parts names when they represent concepts:

~~~ylang
fn int main() {
    let age: int = 19;
    let has_permission: bool = true;
    let old_enough: bool = age >= 18;
    let may_enter: bool = old_enough && has_permission;

    if (may_enter) {
        print("Welcome");
    } else {
        print("Access denied");
    }
    return 0;
}
~~~

The names explain the rule and make it easier to reuse.

## Common mistakes

- Assignment is not comparison: score = 50 assigns; score == 50 compares.
- A condition must be bool. Compare a number explicitly, for example score > 0.
- A broad earlier condition can prevent a later else if branch from ever running.
- Parentheses can clarify how a compound expression is grouped.
- Short-circuit evaluation can skip the right-hand expression.

## Integrated exercise: order eligibility

Write a complete program that decides whether an order can be accepted. Declare these values with explicit types: age (int), order_total (int), has_payment_method (bool), and is_blocked (bool).

Apply these rules in order:

1. If the account is blocked, print Order rejected: account blocked.
2. Otherwise, if the customer is younger than 18, print Order rejected: age restriction.
3. Otherwise, if there is no payment method, print Order rejected: payment required.
4. Otherwise, if the order total is less than or equal to zero, print Order rejected: invalid total.
5. Otherwise, print Order accepted.

Acceptance criteria:
- Use one if / else if / else chain.
- Use comparisons and boolean expressions, not numeric flags.
- Preserve the rule order.
- Test every rejection and one accepted order.
- Explain why a blocked customer who is also under 18 receives the blocked-account message.

## Summary

- Every condition must produce bool.
- Comparisons produce boolean values; assignment and equality comparison are different operations.
- if, else if, and else select one branch in order.
- && / and, || / or, and ! combine or reverse boolean values.
- AND and OR short-circuit, so the right-hand expression may be skipped.

Continue with [Loops](loops.md), or review [Program Structure](language-basics.md).
