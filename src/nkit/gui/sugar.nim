## Flutter-style sugar layer. Every public proc returns a `ViewNode` ready to
## drop into `row()`/`column()` trees, or wires events on existing nodes.
## Constructor-first: common properties are optional params, not chainable
## setters.
import nkit/foundation/event_emitter
import std/math
import nkit/gui/layout
import nkit/gui/theme
import nkit/menu
import nkit/alert
import nkit/gui/popover
import nkit/gui/split_view
import nkit/gui/toolbar
import nkit/gui/animate
import nkit/gui/label
import nkit/gui/button
import nkit/gui/input
import nkit/gui/textarea
import nkit/gui/switch_widget
import nkit/gui/slider
import nkit/gui/progress
import nkit/gui/segmented
import nkit/gui/select
import nkit/gui/imageview
import nkit/gui/badge
import nkit/gui/avatar
import nkit/gui/separator
import nkit/gui/datepicker
import nkit/gui/colorwell
import nkit/gui/scroll
import nkit/gui/webview
import nkit/gui/card
import nkit/gui/tabs
import nkit/gui/sidebar
import nkit/gui/toast
import nkit/gui/accordion
import nkit/gui/stack
import nkit/gui/router
when defined(macosx) and not defined(ios):
  import nkit/menubar
  import nkit/application
  import nkit/gui/table
  import nkit/gui/outline

export layout, theme, label, button, input, textarea, switch_widget, slider,
       progress, segmented, select, imageview, badge, avatar, separator,
       alert, popover, split_view, toolbar, animate,
        datepicker, colorwell, scroll, card, tabs, sidebar, toast, accordion, stack,
        router, webview

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

proc toNode(v: View): ViewNode =
  ViewNode(v)

# ---------------------------------------------------------------------------
# Alert shorthands
# ---------------------------------------------------------------------------

proc alert*(title: string, message = "", style: AlertStyle = asInfo): AlertDialog =
  ## Shorthand for `newAlertDialog`.
  newAlertDialog(title, message, style)

proc showAlert*(title: string, message = "",
                style: AlertStyle = asInfo): AlertDialog =
  ## Creates an alert ready for fluent `.addButton().open()`.
  alert(title, message, style)

# ---------------------------------------------------------------------------
# Text constructors
# ---------------------------------------------------------------------------

proc text*(value: string): ViewNode =
  ## A plain text label.
  toNode(newLabel(value))

proc text*(value: string, size: float64): ViewNode =
  ## A text label with a custom font size.
  let l = newLabel(value)
  l.setFontSize(size)
  toNode(l)

proc text*(value: string, size: float64, weight: FontWeight): ViewNode =
  ## A text label with a custom font size and weight.
  when defined(nkitTrace):
    proc tlog(msg: string) =
      let f = open("/tmp/nkit_nim.log", fmAppend)
      f.writeLine("text: " & msg)
      f.close()
    tlog("newLabel start")
  let l = newLabel(value)
  when defined(nkitTrace): tlog("newLabel done, setFontSize")
  l.setFontSize(size)
  when defined(nkitTrace): tlog("setFontSize done, setFontWeight")
  l.setFontWeight(weight)
  when defined(nkitTrace): tlog("setFontWeight done, about toNode")
  toNode(l)

proc text*(value: string, size: float64, weight: FontWeight,
           color: Color): ViewNode =
  ## A text label with size, weight, and color.
  let l = newLabel(value)
  l.setFontSize(size)
  l.setFontWeight(weight)
  l.setTextColor(color)
  toNode(l)

proc h1*(value: string, color = labelColor()): ViewNode =
  ## Heading 1: 26pt bold.
  let l = newLabel(value)
  l.setFontSize(26.0)
  l.setFontWeight(fwBold)
  l.setTextColor(color)
  toNode(l)

proc h2*(value: string, color = labelColor()): ViewNode =
  ## Heading 2: 20pt semibold.
  let l = newLabel(value)
  l.setFontSize(20.0)
  l.setFontWeight(fwSemibold)
  l.setTextColor(color)
  toNode(l)

proc p*(value: string, color = secondaryLabelColor()): ViewNode =
  ## Body text in secondary label color.
  let l = newLabel(value)
  l.setTextColor(color)
  toNode(l)

# ---------------------------------------------------------------------------
# Button constructors
# ---------------------------------------------------------------------------

proc button*(title: string, style: ButtonStyle = bsPush): ViewNode =
  ## A push button (default), toggle, or other style.
  toNode(newButton(title, style))

proc button*(title: string, style: ButtonStyle, isEnabled: bool): ViewNode =
  ## A button with explicit enabled state.
  let b = newButton(title, style)
  setEnabled(b, isEnabled)
  toNode(b)

proc button*(title: string, onTap: proc(e: ButtonClickEvent)): ViewNode =
  ## A push button with a click handler wired at construction time.
  result = toNode(newButton(title, bsPush))
  onClick(Button(result.view), onTap)

proc checkbox*(title: string, isOn = false): ViewNode =
  ## A checkbox; `isOn` sets the initial state.
  toNode(newButton(title, bsCheckBox))

proc checkbox*(title: string, isOn: bool, isEnabled: bool): ViewNode =
  ## A checkbox with explicit enabled state.
  let b = newButton(title, bsCheckBox)
  setEnabled(b, isEnabled)
  toNode(b)

proc radio*(title: string, isOn = false): ViewNode =
  ## A radio button; `isOn` sets the initial state.
  toNode(newButton(title, bsRadio))

proc radio*(title: string, isOn: bool, isEnabled: bool): ViewNode =
  ## A radio button with explicit enabled state.
  let b = newButton(title, bsRadio)
  setEnabled(b, isEnabled)
  toNode(b)

proc iconButton*(symbolName: string,
                 onTap: proc(e: ButtonClickEvent) = nil): ViewNode =
  ## A borderless icon-only button (refresh/trash style rows).
  let b = newButton("", bsPush)
  b.setSymbol(symbolName)
  b.setBordered(false)
  result = toNode(b)
  if not onTap.isNil:
    onClick(Button(result.view), onTap)

# ---------------------------------------------------------------------------
# Text input constructors
# ---------------------------------------------------------------------------

proc input*(placeholder = "", isEditable = true): ViewNode =
  ## A single-line text field.
  let inp = newInput(placeholder)
  setEditable(inp, isEditable)
  toNode(inp)

proc password*(placeholder = "", isEditable = true): ViewNode =
  ## A password field (hidden text).
  let inp = newPasswordField(placeholder)
  setEditable(inp, isEditable)
  toNode(inp)

proc search*(placeholder = "", isEditable = true): ViewNode =
  ## A search field with magnifying glass icon.
  let inp = newSearchField(placeholder)
  setEditable(inp, isEditable)
  toNode(inp)

proc textarea*(placeholder = "", height = 90.0,
               isEditable = true): ViewNode =
  ## A multi-line text area with a fixed solver height; the width comes
  ## from the parent (stretched in columns). Sized with `sizedBox`, not
  ## `constrainSize`: a native width constraint would fight the solver
  ## frames, and width 0 would collapse the view to a sliver.
  let ta = newTextArea(placeholder)
  setEditable(ta, isEditable)
  sizedBox(height = height, child = toNode(ta))

# ---------------------------------------------------------------------------
# Switch, slider, progress
# ---------------------------------------------------------------------------

proc `switch`*(isOn = false): ViewNode =
  ## A toggle switch.
  toNode(newSwitch(isOn))

proc slider*(value = 50.0, low = 0.0, high = 100.0): ViewNode =
  ## A horizontal slider.
  toNode(newSlider(low, high, value))

proc bar*(value = 0.0): ViewNode =
  ## A horizontal progress bar.
  toNode(newProgress(psBar, value = value))

proc spinner*(): ViewNode =
  ## An indeterminate spinning progress indicator.
  toNode(newProgress(psSpinner))

proc colorwell*(initial = color(0, 122, 255)): ViewNode =
  ## A native color picker swatch.
  toNode(newColorWell(initial))

proc onColorChanged*(n: ViewNode,
    handler: proc(e: ColorChangedEvent)): ListenerId =
  ## Wires a color-change handler on a ColorWell node.
  doAssert n.view of ColorWell, "onColorChanged target is not a colorwell"
  onColorChanged(ColorWell(n.view), handler)

# ---------------------------------------------------------------------------
# Selection controls
# ---------------------------------------------------------------------------

proc segmented*(labels: openArray[string], selected = 0): ViewNode =
  ## A segmented control with `labels`; `selected` highlights one.
  let sc = newSegmented(labels)
  selectIndex(sc, selected)
  toNode(sc)

proc pick*(items: openArray[string]): ViewNode =
  ## A dropdown (NSPopUpButton) populated with `items`.
  toNode(newSelect(items))

when defined(macosx) and not defined(ios):
  proc table*(columns: openArray[string],
              rows: openArray[seq[string]] = [],
              allowMultiple = false): ViewNode =
    ## A sortable multi-column table. Column widths default to 120pt;
    ## adjust with `setColumnWidth` on the `TableView`.
    let t = newTableView(allowMultiple)
    for c in columns:
      discard t.addColumn(c)
    if rows.len > 0:
      t.setRows(@rows)
    toNode(t)

  proc outline*(columns: openArray[string],
                allowMultiple = false): ViewNode =
    ## A disclosure tree. Populate with `setNodes` + `setRowTexts` on
    ## the `OutlineView`; the first column carries the triangles.
    let o = newOutlineView(allowMultiple)
    for c in columns:
      discard o.addColumn(c)
    toNode(o)

# ---------------------------------------------------------------------------
# Decoration
# ---------------------------------------------------------------------------

proc icon*(symbolName: string, pointSize = 16.0, weight = 2): ViewNode =
  ## An SF Symbol icon. `weight` maps to NSFont weight (2 = regular).
  let iv = newImageView()
  iv.setSymbol(symbolName, pointSize)
  toNode(iv)

proc chip*(textValue: string, variant: BadgeVariant = bvDefault): ViewNode =
  ## A small badge / chip.
  toNode(newBadge(textValue, variant))

proc avatar*(name: string, size: AvatarSize = asMedium): ViewNode =
  ## A circular avatar showing the first two characters of `name`.
  let av = newAvatar(size)
  av.setInitials(name)
  toNode(av)

proc divider*(orientation: SeparatorOrientation = soHorizontal,
              thickness = 1.0): ViewNode =
  ## A thin separator line.
  let sep = newSeparator(orientation)
  sep.setThickness(thickness)
  sep.setContentHugging(1, 750.0)
  toNode(sep)

# ---------------------------------------------------------------------------
# Date picker
# ---------------------------------------------------------------------------

proc datePicker*(unixSeconds = 0.0): ViewNode =
  ## A date picker in text-field style.
  let dp = newDatePicker(dpsTextField)
  if unixSeconds > 0.0:
    setUnixSeconds(dp, unixSeconds)
  toNode(dp)

proc datePicker*(style: DatePickerStyle, unixSeconds = 0.0): ViewNode =
  ## A date picker with an explicit style.
  let dp = newDatePicker(style)
  if unixSeconds > 0.0:
    setUnixSeconds(dp, unixSeconds)
  toNode(dp)

# ---------------------------------------------------------------------------
# Web view
# ---------------------------------------------------------------------------

proc webview*(url = "", html = "", javaScriptEnabled = true): ViewNode =
  ## An embedded browser. `url` wins when both `url` and `html` are set.
  ## Has no intrinsic size: place it in `expanded()` or `sizedBox()`.
  let wv = newWebView(javaScriptEnabled)
  if url.len > 0:
    loadUrl(wv, url)
  elif html.len > 0:
    loadHtml(wv, html)
  toNode(wv)

proc webviewWithHandler*(url: string, messageHandler: string,
                         javaScriptEnabled = true): ViewNode =
  ## A web view with a JS message handler pre-registered, so
  ## `window.webkit.messageHandlers.<messageHandler>.postMessage(...)`
  ## reaches Nim as a `WebViewMessageEvent`.
  let wv = newWebView(javaScriptEnabled)
  addMessageHandler(wv, messageHandler)
  if url.len > 0:
    loadUrl(wv, url)
  toNode(wv)

# ---------------------------------------------------------------------------
# Scroll
# ---------------------------------------------------------------------------

proc scroll*(child: ViewNode): ViewNode =
  ## Wraps `child` in a vertical scroll view. The child stays linked so
  ## the solver measures and places it inside the document view.
  let sc = newScroll()
  setDocument(sc, child.view)
  fitWidth(sc)
  result = toNode(sc)
  result.children.add(child)

proc scroll*(child: ViewNode, vertical: bool,
             horizontal: bool): ViewNode =
  ## Wraps `child` in a scroll view with explicit axis toggles.
  let sc = newScroll()
  setDocument(sc, child.view)
  setHasVerticalBar(sc, vertical)
  setHasHorizontalBar(sc, horizontal)
  if vertical and not horizontal:
    fitWidth(sc)
  result = toNode(sc)
  result.children.add(child)

# ---------------------------------------------------------------------------
# Card
# ---------------------------------------------------------------------------

proc card*(title: string, description: string,
           children: varargs[ViewNode]): ViewNode =
  ## A card with title, description, and body children.
  let c = newCard(title, description)
  for child in children:
    addToContent(c, child.view)
  toNode(c)

proc card*(title: string, children: varargs[ViewNode]): ViewNode =
  ## A card with title only.
  let c = newCard(title)
  for child in children:
    addToContent(c, child.view)
  toNode(c)

proc card*(children: varargs[ViewNode]): ViewNode =
  ## A bare card with no header.
  let c = newCard()
  for child in children:
    addToContent(c, child.view)
  toNode(c)

# ---------------------------------------------------------------------------
# Settings forms, banners, feed rows
# ---------------------------------------------------------------------------

proc formRow*(labelText: string, control: ViewNode,
              valueText = ""): ViewNode =
  ## A settings-style row: label on the left, `control` stretched across
  ## the middle, optional readout (e.g. "10.5 pt") on the right.
  if valueText.len > 0:
    row(text(labelText), expanded(control), p(valueText))
  else:
    row(text(labelText), expanded(control))

proc sliderRow*(labelText: string, value = 50.0, low = 0.0, high = 100.0,
                formatValue: proc(v: float64): string = nil,
                onChange: proc(v: float64) = nil): ViewNode =
  ## A settings row with a live value readout that tracks the slider.
  let fmt = if formatValue.isNil:
    proc(v: float64): string = $int(v.round())
  else:
    formatValue
  let s = newSlider(low, high, value)
  let readoutLabel = newLabel(fmt(value))
  discard onChanged(s, proc(e: SliderChangedEvent) =
    setText(readoutLabel, fmt(e.value))
    if not onChange.isNil:
      onChange(e.value))
  column(text(labelText),
    row(expanded(toNode(s)), toNode(readoutLabel))).crossAlign(caStretch)

proc colorStopRow*(hexLabel, alongText: string, initial: Color,
                   onRemove: proc(e: ButtonClickEvent) = nil,
                   onColor: proc(c: Color) = nil): ViewNode =
  ## One gradient-stop row: hex caption, position slider, color well,
  ## Remove button. Wire `onColor` to persist the picked color.
  let well = newColorWell(initial)
  if not onColor.isNil:
    onColorChanged(well, proc(e: ColorChangedEvent) = onColor(e.color))
  let stopSlider = slider(50.0)
  let removeBtn = button("Remove")
  if not onRemove.isNil:
    discard onClick(Button(removeBtn.view), onRemove)
  row(
    column(text(hexLabel), p(alongText)),
    expanded(stopSlider),
    toNode(well),
    removeBtn
  )

proc infoBanner*(iconSymbol, title, subtitle, actionTitle: string,
                 onAction: proc(e: ButtonClickEvent)): ViewNode =
  ## An update-banner card: icon, two-line text, trailing action button.
  card(
    row(
      icon(iconSymbol, 32.0),
      expanded(column(h2(title), p(subtitle))),
      button(actionTitle, onAction)
    )
  )

proc feedRow*(iconSymbol, title, subtitle: string,
              onRefresh: proc(e: ButtonClickEvent) = nil,
              onDelete: proc(e: ButtonClickEvent) = nil): ViewNode =
  ## A feed-list row: icon, bold title + gray subtitle, trailing
  ## refresh/trash icon buttons.
  let refreshBtn = iconButton("arrow.clockwise", onRefresh)
  let deleteBtn = iconButton("trash", onDelete)
  row(
    icon(iconSymbol, 24.0),
    expanded(column(text(title, 14.0, fwSemibold), p(subtitle))),
    refreshBtn,
    deleteBtn
  )

# ---------------------------------------------------------------------------
# Tabs
# ---------------------------------------------------------------------------

proc tabs*(labels: openArray[string]): ViewNode =
  ## A tab bar with labels; content pages added later via `addPage`.
  toNode(newTabs(labels))

proc tabs*(pages: openArray[tuple[label: string,
            child: ViewNode]]): ViewNode =
  ## A tab bar where each entry pairs a label with a content view.
  var labels = newSeq[string](pages.len)
  for i, p in pages:
    labels[i] = p.label
  let t = newTabs(labels)
  for i, p in pages:
    addPage(t, i, p.child.view, showNow = (i == 0))
  toNode(t)

# ---------------------------------------------------------------------------
# Sidebar
# ---------------------------------------------------------------------------

proc sidebar*(items: openArray[string]): ViewNode =
  ## A sidebar listing `items`; selection tracked internally.
  ## Tip: inside a stretched row, anchor it top with
  ## `column(sizedBox(width = 200.0, child = sidebar(...)), spacer())`,
  ## otherwise a taller-than-content viewport leaves it bottom-hugging.
  let sb = newSidebar()
  for item in items:
    discard addItem(sb, item)
  toNode(sb)

proc sidebar*(items: openArray[string],
              onSelectItem: proc(idx: int)): ViewNode =
  ## A sidebar with a selection callback.
  let sb = newSidebar()
  for item in items:
    discard addItem(sb, item)
  onSelect(sb, proc(e: SidebarSelectEvent) = onSelectItem(e.itemIndex))
  toNode(sb)

# ---------------------------------------------------------------------------
# Toast
# ---------------------------------------------------------------------------

proc showToast*(title, message: string,
                durationMs = 4000.0): uint32 =
  ## Fires a floating toast in the bottom-right corner. Returns a toast ID.
  show(sharedToastManager(), title, message, durationMs)

# ---------------------------------------------------------------------------
# Accordion
# ---------------------------------------------------------------------------

type
  AccordionEntryData* = tuple[title: string, content: ViewNode,
                              contentHeight: float64]

proc accordionItem*(title: string, content: ViewNode,
                    contentHeight = 0.0): AccordionEntryData =
  ## Builds a single accordion entry for use with `accordion`.
  (title, content, contentHeight)

proc accordion*(items: varargs[AccordionEntryData],
                singleOpen = true): ViewNode =
  ## An accordion populated from `accordionItem` entries.
  let acc = newAccordion(singleOpen)
  for item in items:
    discard addItem(acc, item.title, item.content.view, item.contentHeight)
  toNode(acc)

proc accordion*(titles: openArray[string],
                contents: openArray[ViewNode],
                singleOpen = true): ViewNode =
  ## An accordion with paired titles and content views.
  doAssert titles.len == contents.len,
    "accordion: titles and contents must have the same length"
  let acc = newAccordion(singleOpen)
  for i in 0 ..< titles.len:
    discard addItem(acc, titles[i], contents[i].view)
  toNode(acc)

# ---------------------------------------------------------------------------
# Popover
# ---------------------------------------------------------------------------

proc showPopover*(child: ViewNode,
                  sz: Size = size(240.0, 130.0),
                  background: Color = controlBackgroundColor()): proc(e: ButtonClickEvent) =
  ## Returns an onClick handler that toggles a popover anchored to the
  ## button that was pressed.
  var pop: Popover = nil
  return proc(e: ButtonClickEvent) =
    if not pop.isNil and pop.isShown():
      pop.close()
      return
    if not pop.isNil:
      pop.destroy()
    pop = newPopover(sz.width, sz.height)
    setBackgroundColor(pop, background)
    let anchor = findView(e.buttonId.uint32)
    addSubview(pop, child.view)
    fillParent(child.view, left = 16.0, top = 16.0, right = 16.0, bottom = 16.0)
    if not anchor.isNil:
      pop.show(anchor, peBottom)

# ---------------------------------------------------------------------------
# Event wiring on ViewNode (resolved by handler event type)
# ---------------------------------------------------------------------------

proc onClick*(n: ViewNode,
              handler: proc(e: ButtonClickEvent)): ListenerId {.discardable.} =
  ## Wires a click handler on a Button node.
  doAssert n.view of Button, "onClick target is not a button"
  onClick(Button(n.view), handler)

proc onToggled*(n: ViewNode,
                handler: proc(e: SwitchToggledEvent)): ListenerId {.discardable.} =
  ## Wires a toggle handler on a SwitchWidget node.
  doAssert n.view of SwitchWidget, "onToggled target is not a switch"
  onToggled(SwitchWidget(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: InputChangedEvent)): ListenerId =
  ## Wires a change handler on an Input node.
  doAssert n.view of Input, "onChanged target is not an input"
  onChanged(Input(n.view), handler)

proc onSubmitted*(n: ViewNode,
                  handler: proc(e: InputSubmittedEvent)): ListenerId =
  ## Wires a submission handler on an Input node.
  doAssert n.view of Input, "onSubmitted target is not an input"
  onSubmitted(Input(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: SliderChangedEvent)): ListenerId =
  ## Wires a change handler on a Slider node.
  doAssert n.view of Slider, "onChanged target is not a slider"
  onChanged(Slider(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: SelectChangedEvent)): ListenerId =
  ## Wires a change handler on a Select node.
  doAssert n.view of Select, "onChanged target is not a select"
  onChanged(Select(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: SegmentedSelectEvent)): ListenerId =
  ## Wires a selection handler on a SegmentedControl node.
  doAssert n.view of SegmentedControl,
    "onChanged target is not a segmented control"
  onSelect(SegmentedControl(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: TextAreaChangedEvent)): ListenerId =
  ## Wires a change handler on a TextArea node.
  doAssert n.view of TextArea, "onChanged target is not a textarea"
  onChanged(TextArea(n.view), handler)

proc onFocus*(n: ViewNode,
              handler: proc(e: TextAreaFocusEvent)): ListenerId =
  ## Wires a focus handler on a TextArea node.
  doAssert n.view of TextArea, "onFocus target is not a textarea"
  onFocus(TextArea(n.view), handler)

proc onBlur*(n: ViewNode,
             handler: proc(e: TextAreaBlurEvent)): ListenerId =
  ## Wires a blur handler on a TextArea node.
  doAssert n.view of TextArea, "onBlur target is not a textarea"
  onBlur(TextArea(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: DateChangedEvent)): ListenerId =
  ## Wires a date-change handler on a DatePicker node.
  doAssert n.view of DatePicker, "onChanged target is not a date picker"
  onDateChanged(DatePicker(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: TabChangedEvent)): ListenerId =
  ## Wires a page-change handler on a Tabs node.
  doAssert n.view of Tabs, "onChanged target is not a tabs view"
  onChanged(Tabs(n.view), handler)

proc onSelect*(n: ViewNode,
               handler: proc(e: SidebarSelectEvent)): ListenerId =
  ## Wires a selection handler on a Sidebar node.
  doAssert n.view of Sidebar, "onSelect target is not a sidebar"
  onSelect(Sidebar(n.view), handler)

when defined(macosx) and not defined(ios):
  proc onTableSelection*(n: ViewNode,
      handler: proc(e: TableSelectionEvent)): ListenerId =
    ## Wires a selection handler on a TableView node.
    doAssert n.view of TableView, "onTableSelection target is not a table"
    onSelection(TableView(n.view), handler)

  proc onTableSort*(n: ViewNode,
      handler: proc(e: TableSortEvent)): ListenerId =
    ## Wires a header-sort handler on a TableView node.
    doAssert n.view of TableView, "onTableSort target is not a table"
    onSort(TableView(n.view), handler)

  proc onTableActivate*(n: ViewNode,
      handler: proc(e: TableActivateEvent)): ListenerId =
    ## Wires a double-click handler on a TableView node.
    doAssert n.view of TableView, "onTableActivate target is not a table"
    onActivate(TableView(n.view), handler)

  proc onOutlineSelection*(n: ViewNode,
      handler: proc(e: OutlineSelectionEvent)): ListenerId =
    ## Wires a selection handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineSelection target is not an outline"
    onSelection(OutlineView(n.view), handler)

  proc onOutlineExpand*(n: ViewNode,
      handler: proc(e: OutlineExpandEvent)): ListenerId =
    ## Wires an expand handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineExpand target is not an outline"
    onExpand(OutlineView(n.view), handler)

  proc onOutlineCollapse*(n: ViewNode,
      handler: proc(e: OutlineCollapseEvent)): ListenerId =
    ## Wires a collapse handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineCollapse target is not an outline"
    onCollapse(OutlineView(n.view), handler)

  proc onOutlineActivate*(n: ViewNode,
      handler: proc(e: OutlineActivateEvent)): ListenerId =
    ## Wires a double-click handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineActivate target is not an outline"
    onActivate(OutlineView(n.view), handler)

  proc onTableCheck*(n: ViewNode,
      handler: proc(e: TableCheckEvent)): ListenerId =
    ## Wires a checkbox-toggled handler on a TableView node.
    doAssert n.view of TableView, "onTableCheck target is not a table"
    onCheck(TableView(n.view), handler)

  proc onTableEdit*(n: ViewNode,
      handler: proc(e: TableEditEvent)): ListenerId =
    ## Wires a cell-commit handler on a TableView node.
    doAssert n.view of TableView, "onTableEdit target is not a table"
    onEdit(TableView(n.view), handler)

  proc onTableReorder*(n: ViewNode,
      handler: proc(e: TableReorderEvent)): ListenerId =
    ## Wires a row-drop handler on a TableView node.
    doAssert n.view of TableView, "onTableReorder target is not a table"
    onReorder(TableView(n.view), handler)

  proc onTableFileDrop*(n: ViewNode,
      handler: proc(e: TableFileDropEvent)): ListenerId =
    ## Wires a file-drop handler on a TableView node.
    doAssert n.view of TableView, "onTableFileDrop target is not a table"
    onFileDrop(TableView(n.view), handler)

  proc onOutlineCheck*(n: ViewNode,
      handler: proc(e: OutlineCheckEvent)): ListenerId =
    ## Wires a checkbox-toggled handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineCheck target is not an outline"
    onCheck(OutlineView(n.view), handler)

  proc onOutlineEdit*(n: ViewNode,
      handler: proc(e: OutlineEditEvent)): ListenerId =
    ## Wires a cell-commit handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineEdit target is not an outline"
    onEdit(OutlineView(n.view), handler)

  proc onOutlineMove*(n: ViewNode,
      handler: proc(e: OutlineMoveEvent)): ListenerId =
    ## Wires a node-drop handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineMove target is not an outline"
    onMove(OutlineView(n.view), handler)

  proc onOutlineFileDrop*(n: ViewNode,
      handler: proc(e: OutlineFileDropEvent)): ListenerId =
    ## Wires a file-drop handler on an OutlineView node.
    doAssert n.view of OutlineView, "onOutlineFileDrop target is not an outline"
    onFileDrop(OutlineView(n.view), handler)

proc onChanged*(n: ViewNode,
                handler: proc(e: AccordionChangedEvent)): ListenerId =
  ## Wires an expand/collapse handler on an Accordion node.
  doAssert n.view of Accordion, "onChanged target is not an accordion"
  onChanged(Accordion(n.view), handler)

proc onLoadStarted*(n: ViewNode,
                    handler: proc(e: WebViewStartedEvent)): ListenerId =
  ## Wires a load-started handler on a WebView node.
  doAssert n.view of WebView, "onLoadStarted target is not a webview"
  onLoadStarted(WebView(n.view), handler)

proc onLoadFinished*(n: ViewNode,
                     handler: proc(e: WebViewFinishedEvent)): ListenerId =
  ## Wires a load-finished handler on a WebView node.
  doAssert n.view of WebView, "onLoadFinished target is not a webview"
  onLoadFinished(WebView(n.view), handler)

proc onLoadFailed*(n: ViewNode,
                   handler: proc(e: WebViewFailedEvent)): ListenerId =
  ## Wires a load-failed handler on a WebView node.
  doAssert n.view of WebView, "onLoadFailed target is not a webview"
  onLoadFailed(WebView(n.view), handler)

proc onProgress*(n: ViewNode,
                 handler: proc(e: WebViewProgressEvent)): ListenerId =
  ## Wires a progress handler on a WebView node.
  doAssert n.view of WebView, "onProgress target is not a webview"
  onProgress(WebView(n.view), handler)

proc onMessage*(n: ViewNode,
                handler: proc(e: WebViewMessageEvent)): ListenerId =
  ## Wires a JS-message handler on a WebView node.
  doAssert n.view of WebView, "onMessage target is not a webview"
  onMessage(WebView(n.view), handler)

proc onJsResult*(n: ViewNode,
                 handler: proc(e: WebViewJsResultEvent)): ListenerId =
  ## Wires a JS-evaluation-result handler on a WebView node.
  doAssert n.view of WebView, "onJsResult target is not a webview"
  onJsResult(WebView(n.view), handler)

proc onNavigationRequested*(n: ViewNode,
    handler: proc(e: WebViewNavigationEvent)): ListenerId =
  ## Wires a navigation-policy handler on a WebView node.
  doAssert n.view of WebView, "onNavigationRequested target is not a webview"
  onNavigationRequested(WebView(n.view), handler)

proc onJsAlert*(n: ViewNode,
    handler: proc(e: WebViewAlertEvent)): ListenerId =
  doAssert n.view of WebView, "onJsAlert target is not a webview"
  onJsAlert(WebView(n.view), handler)

proc onJsConfirm*(n: ViewNode,
    handler: proc(e: WebViewConfirmEvent)): ListenerId =
  doAssert n.view of WebView, "onJsConfirm target is not a webview"
  onJsConfirm(WebView(n.view), handler)

proc onJsPrompt*(n: ViewNode,
    handler: proc(e: WebViewPromptEvent)): ListenerId =
  doAssert n.view of WebView, "onJsPrompt target is not a webview"
  onJsPrompt(WebView(n.view), handler)

proc onNewWindow*(n: ViewNode,
    handler: proc(e: WebViewNewWindowEvent)): ListenerId =
  doAssert n.view of WebView, "onNewWindow target is not a webview"
  onNewWindow(WebView(n.view), handler)

proc onPdfResult*(n: ViewNode,
    handler: proc(e: WebViewPdfEvent)): ListenerId =
  doAssert n.view of WebView, "onPdfResult target is not a webview"
  onPdfResult(WebView(n.view), handler)

proc onSnapshotResult*(n: ViewNode,
    handler: proc(e: WebViewSnapshotEvent)): ListenerId =
  doAssert n.view of WebView, "onSnapshotResult target is not a webview"
  onSnapshotResult(WebView(n.view), handler)

proc onCookiesResult*(n: ViewNode,
    handler: proc(e: WebViewCookiesEvent)): ListenerId =
  doAssert n.view of WebView, "onCookiesResult target is not a webview"
  onCookiesResult(WebView(n.view), handler)

when defined(macosx) and not defined(ios):
  proc webviewEx*(opts: WebViewOptions): ViewNode =
    ## An embedded browser with full options (private store, custom UA).
    toNode(newWebViewEx(opts))

  proc withContextMenu*(n: ViewNode, m: Menu): ViewNode =
    ## Attaches `m` as the right-click menu of `n` and returns `n`
    ## for chaining inside `row`/`column` trees.
    setContextMenu(n.view, m)
    n

  proc mainMenuBar*(app: Application, appName: string): StandardMenuBar =
    ## Builds the standard App/Edit/Window/Help bar and installs it as
    ## the application menu in one call. Insert custom top menus
    ## (File, View, …) into `result.bar` with `addTopMenu` afterwards.
    result = standardMenuBar(appName)
    app.setMainMenu(result.bar)

# ---------------------------------------------------------------------------
# Text helpers routed by runtime widget kind
# ---------------------------------------------------------------------------

proc setText*(n: ViewNode, value: string) =
  ## Sets the visible text on Label, Button, Input, TextArea, or Badge.
  let v = n.view
  if v of Label:
    setText(Label(v), value)
  elif v of Button:
    setTitle(Button(v), value)
  elif v of Input:
    setText(Input(v), value)
  elif v of TextArea:
    setText(TextArea(v), value)
  elif v of Badge:
    setText(Badge(v), value)

proc getText*(n: ViewNode): string =
  ## Returns the visible text from Label, Button, Input, or TextArea.
  let v = n.view
  if v of Label:
    getText(Label(v))
  elif v of Button:
    getTitle(Button(v))
  elif v of Input:
    getText(Input(v))
  elif v of TextArea:
    getText(TextArea(v))
  else:
    ""
