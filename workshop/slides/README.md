# Slides

The instructor's slide deck. It covers the parts of the workshop that are explained and not built: what a software factory is, how each lane matures, and what graduation takes. The words on the slides are defined in the [glossary](../../GLOSSARY.md).

## Render the deck

The deck is Markdown, one file per section, rendered with [pandoc](https://pandoc.org/) to a [reveal.js](https://revealjs.com/) presentation. The dev container installs pandoc 3.1.3. Run this at the repository root:

```bash
pandoc --to revealjs --standalone --slide-level 2 --output workshop/slides/deck.html workshop/slides/[0-9]*.md
```

Open `workshop/slides/deck.html` in a browser. The page loads reveal.js from unpkg.com, so it needs a network connection. Press `S` to open the speaker view with the notes, and `Esc` for an overview of every slide. Git ignores `deck.html`.

## The files

The shell expands `[0-9]*.md` in name order, which is the order of the sections.

| File | Section |
| --- | --- |
| `01-orientation.md` | The software factory, the seven lanes, activities, state labels and the rule for the labs |
| `02-arc.md` | The greenfield ticket, the brownfield checkpoint and the time envelope |
| `03-intake.md` | Intake |
| `04-specification.md` | Specification |
| `05-build.md` | Build |
| `06-review.md` | Review |
| `07-deploy.md` | Deploy |
| `08-operate.md` | Operate |
| `09-test.md` | Test, and where verification of the unit under change happens |
| `10-graduation.md` | Graduation, lane by lane |
| `11-escalation.md` | Escalation |
| `12-wrap-up.md` | Wrap-up and next steps |

## Writing a slide

A level-one heading (`#`) opens a section and a level-two heading (`##`) opens a slide. Every slide ends with its speaker notes in a pandoc `notes` block:

```markdown
## A new ticket starts with needs-triage

The slide's text.

::: notes
What the instructor says.
:::
```

The text on the slides follows [the writing rules](../../docs/agents/writing.md) and uses no word the glossary lists under "Avoid". The deck calls the deterministic checks that guard a handoff "checks", where some tickets in the spec say "gate": the glossary lists "gate" under "Avoid".

The content comes from the spec in [issue #22](https://github.com/JoranBergfeld/software-factory-workshop/issues/22). When a lane's README lands under `workshop/`, its slides follow that README.

## Test

`bash workshop/slides/tests/slides-test.sh` renders the deck and checks that the sections are in order, that every slide has speaker notes, that every lane section has its activities, maturity steps and progression criteria, and that no slide uses a word the glossary or the writing rules say to avoid.
