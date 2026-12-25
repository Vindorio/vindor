//// The sample document, embedded as a string: `rde_core` is pure (no file I/O), so
//// the golden test reads it from here, not from disk. Kept identical to
//// `test/fixtures/squares.md`, which exists so a human (or a later CLI) can read it
//// as a normal file.

pub const squares_doc = "+++
id = \"squares\"
title = \"Squares, the prototype way\"

[[concept]]
id = \"lists\"
name = \"Lists\"

[[concept]]
id = \"loops\"
name = \"Loops\"
requires = lists

[[input]]
id = \"n\"
+++

A list holds values in order.

```cell id=make-nums provides=nums
nums = [1, 2, 3, 4, 5]
```

```cell id=loop-squares uses=n provides=squares
squares = [i * i for i in range(1, n + 1)]
```

```cell id=sum-squares uses=squares provides=total hidden
total = sum(squares)
```

The first {{ n }} squares add up to {{ total }}.

We are {{ mastery(loops) }} sure you have loops.

:::variant id=explain-loops concept=loops level=intro
A `for` loop runs its body once for each item.
:::
"
