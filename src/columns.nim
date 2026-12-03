import std/[sequtils, strutils]

proc aligned*(rows: seq[seq[string]]): seq[string] =
  ## One line per row, every column as wide as its widest cell. A column no row
  ## has anything in is left out rather than kept as a gap.
  if rows.len == 0:
    return
  let columns = rows.mapIt(it.len).max()
  var widths = newSeq[int](columns)
  for row in rows:
    for column, cell in row:
      widths[column] = max(widths[column], cell.len)
  for row in rows:
    var cells: seq[string]
    for column, cell in row:
      if widths[column] > 0:
        cells.add(cell.alignLeft(widths[column]))
    result.add(cells.join("  ").strip(leading = false))
