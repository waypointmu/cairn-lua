# element

Source: `src/element.lua`.

## `Element`

*class*

The shared base of everything inside a window. Its properties (`visible`, `text`, `value`, ...)
are read and written with `el.name`; a write queues a patch to the host.


```lua
class Element
```

### `Element:set`

Sets several properties in one call.

- `props`: table Property names and values.
- Returns: Element This node.
```lua
label:set({ text = "Hello", align = "center" })
```

```lua
function Element:set(props)
```

### `Element:bind`

Binds a property to live data (`"gmcp:Char.Vitals.hp"`, `"data:ops.target"`, `"var:x"`,
`"cmcp:..."`) or to a computed value. It is evaluated natively whenever the data changes.

- `prop`: string The property name.
- `source`: string|Computed The source path, or a computed value.
- Returns: Element This node.
```lua
gauge:bind("value", "gmcp:Char.Vitals.hp")
```

```lua
function Element:bind(prop, source)
```

### `Element:unbind`

Removes a binding from a property.

- `prop`: string The property name.
- Returns: Element This node.

```lua
function Element:unbind(prop)
```

### `Element:on`

Listens to an event. Events bubble from the element through its containers to the window and
the WindowManager. Chainable.

- `ev`: string The event name, such as `"press"`, `"select"` or `"change"`.
- `fn`: function The listener, called with the event table.
- Returns: Element This node.

```lua
function Element:on(ev, fn)
```

### `Element:off`

Removes an event listener.

- `ev`: string The event name.
- `fn`: function The listener to remove.
- Returns: Element This node.

```lua
function Element:off(ev, fn)
```

### `Element:variants`

Per-display adaptations: `{ tui = {...}, reader = {...}, narrow = {...}, gui = {...} }`,
chosen by the engine.

- `v`: table Variant name to property table.
- Returns: Element This node.

```lua
function Element:variants(v)
```

### `Element:animate`

Animates properties of this node from their current values to the given ones (GMCP+ section
3.2.17). The renderer steps it; no script runs per frame. The legacy form
`el:animate(prop, value, ms, ease)` is kept for one cairn version.

- `to`: table|string The property values to reach, by name; or, legacy, a property name.
- `opts`: table|any Timing and easing (see `cairn.anim.tween`); or, legacy, the value.
- Returns: AnimHandle The handle.
- Raises: `UNKNOWN_EASING` or `LIMIT_EXCEEDED`.
- **Degrades:** On a host without animation: the end state is set at once.
```lua
el:animate({ opacity = 0 }, { ms = 300, ease = "outCubic" })
```

```lua
function Element:animate(...)
```

### `Element:effect`

Plays a standard effect on this node (GMCP+ section 3.2.17).

- `name`: string One of the six standard effects.
- `opts`: table|nil `period`, `ms` and `onDone`.
- Returns: AnimHandle The handle.
- Raises: `UNKNOWN_EFFECT`.
```lua
el:effect("pulse", { period = 1000 })
```

```lua
function Element:effect(name, opts)
```

### `Element:dispose`

Unmounts and frees the element.

```lua
el:dispose()
```

```lua
function Element:dispose()
```

### `Element.visible`

Whether the node is shown. Setting it hides or shows the node.


```lua
Element._getters.visible = function(self) return self:_get("visible") end
```

### `Element.enabled`

Whether the node takes input.


```lua
Element._getters.enabled = function(self) return self:_get("enabled") end
```

### `Element.label`

The node's visible label.


```lua
Element._getters.label = function(self) return self:_get("label") end
```

### `Element.role`

The node's role: a theme colour role, such as `"p"` or `"alert"`.


```lua
Element._getters.role = function(self) return self:_get("role") end
```

### `Element.tooltip`

The hover text.


```lua
Element._getters.tooltip = function(self) return self:_get("tooltip") end
```

### `Element.style`

The node's style table.


```lua
Element._getters.style = function(self) return self:_get("style") end
```

### `Element.text`

The node's text.


```lua
Element._getters.text = function(self) return self:_get("text") end
```

### `Element.value`

The node's value: a number, text or boolean, by widget.


```lua
Element._getters.value = function(self) return self:_get("value") end
```

### `Element.max`

The top of the value's range (gauges, bars).


```lua
Element._getters.max = function(self) return self:_get("max") end
```

### `Element.items`

The node's items: rows for a list, nodes for a tree.


```lua
Element._getters.items = function(self) return self:_get("items") end
```

### `Element.fill`

The fill colour.


```lua
Element._getters.fill = function(self) return self:_get("fill") end
```

### `Element.color`

The text colour.


```lua
Element._getters.color = function(self) return self:_get("color") end
```

### `Element.placeholder`

The hint shown in an empty input.


```lua
Element._getters.placeholder = function(self) return self:_get("placeholder") end
```

### `Element.contacts`

The contacts a radar or viewscreen shows.


```lua
Element._getters.contacts = function(self) return self:_get("contacts") end
```

### `Element.lines`

The lines a console shows.


```lua
Element._getters.lines = function(self) return self:_get("lines") end
```

### `Element.src`

The picture's source.


```lua
Element._getters.src = function(self) return self:_get("src") end
```

### `Element.alt`

The alternative text for a picture or scene.


```lua
Element._getters.alt = function(self) return self:_get("alt") end
```

## `Container`

*class*

A container of elements. The child nodes are in `children`, in order.


```lua
class Container
```

### `Container:add`

Adds children at the end.

- `...`: Element|string|nil The children. Strings become labels; nil and false are skipped.
- Returns: Container This container.

```lua
function Container:add(...)
```

### `Container:insert`

Inserts a child at a position.

- `i`: number The position (1-based); -1, or a position past the end, appends.
- `c`: Element|string|nil The child.
- Returns: Container This container.

```lua
function Container:insert(i, c)
```

### `Container:remove`

Removes a child.

- `c`: Element The child.
- Returns: Container This container.

```lua
function Container:remove(c)
```

### `Container:clear`

Removes every child.

- Returns: Container This container.

```lua
function Container:clear()
```

### `Container:find`

Finds an element of this package by id, below this container.

- `id`: string The element's id.
- Returns: Element|nil The element, or nil.

```lua
function Container:find(id)
```
