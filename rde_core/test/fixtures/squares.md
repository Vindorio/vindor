+++
id = "squares"
title = "Squares, the prototype way"

[[concept]]
id = "lists"
name = "Lists"

[[concept]]
id = "loops"
name = "Loops"
requires = lists

[[input]]
id = "n"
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
