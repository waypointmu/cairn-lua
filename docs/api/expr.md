# expr

Source: `src/expr.lua`.

## `format`

*function*

A value as text: whole numbers without a decimal point, nil as "".


```lua
function M.format(v)
```

## `FUNCTIONS`

*value*

The function names, sorted: what a host reports as `abi.expr.functions`.


```lua
M.FUNCTIONS = {}
```

## `compile`

*function*

Compiles an expression to a function of `lookup(name) -> value` (the first part of a dotted name).

- Raises: A string error for text that is not an expression.

```lua
function M.compile(source)
```

## `eval`

*function*

Evaluates an expression with a table of names.

```lua
cairn_expr.eval("pct(hp, max) .. ''", { hp = 5, max = 10 })
```

```lua
function M.eval(source, names)
```
