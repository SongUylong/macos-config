// Meeting notes PDF (filled in by meeting.sh: @TITLE@, @WHEN@, @DURATION@; body.typ comes from pandoc).
#let accent = rgb("#6b4fd8")
#let ink = rgb("#1b1533")
#let soft = rgb("#6f6a85")
#let horizontalrule = line(length: 100%, stroke: 0.5pt + rgb("#d9d4ec"))

#set document(title: "@TITLE@")
#set page(paper: "a4", margin: (x: 2.1cm, top: 2.2cm, bottom: 2cm),
  footer: context [
    #set text(8pt, fill: soft)
    #grid(columns: (1fr, auto), [Meeting notes · @WHEN@], [#counter(page).display() / #counter(page).final().first()])
  ])
#set text(font: ("Helvetica Neue", "Arial"), size: 10.5pt, fill: ink, lang: "en")
#set par(leading: 0.72em, justify: false)
#show heading.where(level: 2): it => block(above: 1.5em, below: 0.7em)[
  #set text(11pt, weight: "bold", fill: accent, tracking: 0.06em)
  #upper(it.body)
  #v(-0.45em)
  #line(length: 100%, stroke: 0.6pt + rgb("#d9d4ec"))
]
#show quote: it => block(fill: rgb("#f4f1ff"), stroke: (left: 3pt + accent), inset: (x: 12pt, y: 10pt), radius: 2pt, width: 100%)[
  #set text(11pt)
  #it.body
]
#set table(stroke: (x, y) => (bottom: 0.5pt + rgb("#d9d4ec")), inset: (x: 8pt, y: 7pt),
  fill: (x, y) => if y == 0 { rgb("#f4f1ff") })
#show table.cell.where(y: 0): set text(weight: "bold", fill: accent, size: 9.5pt)
#set list(marker: text(fill: accent)[▪], indent: 2pt, body-indent: 8pt, spacing: 0.75em)

// header
#block(width: 100%, below: 1.4em)[
  #text(8.5pt, weight: "bold", fill: accent, tracking: 0.18em)[MEETING NOTES]
  #v(-0.3em)
  #text(21pt, weight: "bold")[@TITLE@]
  #v(-0.5em)
  #text(9.5pt, fill: soft)[@WHEN@ #h(0.6em) · #h(0.6em) @DURATION@]
  #v(-0.2em)
  #line(length: 100%, stroke: 1.5pt + accent)
]

#include "body.typ"
