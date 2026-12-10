# Writing rules

These rules hold for every document in this repository and for every ticket and comment on its tracker. They cover prose. Code, command output and text quoted from a source keep their wording.

The rules are built on Wikipedia's [Signs of AI writing](https://en.wikipedia.org/wiki/Wikipedia:Signs_of_AI_writing), a list of the writing and formatting habits typical of AI chatbots. This file treats that list as a catalogue of what to avoid, and it names the habits that turn up most in technical writing.

The list warns that its entries are signs of a problem and that removing a sign leaves the problem in place. Its account of the cause is that a chatbot smooths a specific fact into a generic statement that could apply to many topics. Take "crucial" out of such a statement and it is still generic. Write the fact, or delete the sentence.

Words and phrases in quotation marks in this file are examples of what to avoid.

## What to write

- Use plain verbs: is, has, used, wrote.
- State the specific fact. Give the number, the name, the date or the command.
- Let sentence length vary.
- Say a thing once.
- Use one word for one thing. The [glossary](../../GLOSSARY.md) defines the words and lists the ones to avoid.

## Words

A sentence that says how important something is gives the reader no fact about it. The usual carriers are "crucial", "key", "pivotal", "testament", "underscores" and "highlights". Say what the thing does and leave the judgement to the reader.

| Avoid | Write |
| --- | --- |
| Preflight plays a crucial role in the workshop. | Preflight exits non-zero when the container has no .NET 11 SDK. |

"Serves as", "stands as", "features", "offers" and "boasts" turn up where a plain verb would do. Use the plain verb.

| Avoid | Write |
| --- | --- |
| The `needs-triage` label serves as the entry point to Intake. | A new ticket starts with `needs-triage`. |
| The tracker boasts three issue forms. | The tracker has three issue forms. |

The list also tracks, year by year, the vocabulary that chatbots overuse. It includes "additionally", "align with", "delve", "enhance", "foster", "leverage", "showcase", "multifaceted" and "prioritize". A plainer word is nearly always available.

| Avoid | Write |
| --- | --- |
| Additionally, the agent leaves a comment. | The agent also leaves a comment. |
| Leverage the tracker's labels field. | Use the tracker's labels field. |

Any of these words is fine in its literal sense. An API key is a key, and a diff viewer highlights changed lines.

## Sentences

A sentence can end in a clause that opens with an -ing verb and adds commentary: "ensuring that", "highlighting the", "reflecting a". Cut the clause. If it hid a fact, give that fact its own sentence.

| Avoid | Write |
| --- | --- |
| Preflight runs before the workshop, ensuring a smooth start for every participant. | Preflight runs before the workshop and again at its start. |

Contrast for effect knocks down a claim nobody made: "not just X but Y", "not X but Y", "it's not X, it's Y", and "Y rather than X". State Y. Keep the contrast only when a reader would otherwise assume X.

| Avoid | Write |
| --- | --- |
| A lane is not just a folder, it is a promise about an outcome. | A lane owns one outcome. |

A list of three used for rhythm fills a sentence with items picked for the beat: "fast, reliable and scalable". List the items that exist. Two items make a list of two, and a list of three is fine when there are three.

When every sentence has the same short length, the text reads like a drumbeat. Join sentences that belong together, and let a sentence run long when its thought is long.

## Formatting

A bullet that opens with a bold label and a colon is a heading squeezed into a list. Write the bullet as a sentence, or use a table when every item has the same fields. Keep bold out of running prose.

| Avoid | Write |
| --- | --- |
| `- **Tracker:** local Markdown by default` | `- The default tracker is local Markdown.` |

Four more formatting habits have direct replacements.

| Avoid | Write |
| --- | --- |
| Title Case Headings | Sentence case headings |
| Emoji in headings | Words only |
| Curly quotation marks and apostrophes | The straight ones on the keyboard |
| Em dashes | A comma, a colon, parentheses or a second sentence |

## Things to leave out

A closing summary repeats what the reader has just read. It shows up as "In summary", as "Overall", or as a last section named "Challenges" or "Future". Stop when the content stops.

Chat left in the text belongs to the conversation that produced it: "here is", "I hope this helps", "let me know". Start with the content. If a comment needs an answer, ask the question.

A disclaimer about what the sources do or don't establish hedges and tells the reader nothing: "based on available information", "the sources do not by themselves establish". If something was not verified, name it and say what is known.

| Avoid | Write |
| --- | --- |
| Based on available documentation, compatibility may be limited. | Not run. CodeQL's documentation lists support up to .NET 10, and eShop pins .NET 11. |

A vague authority cannot be looked up: "experts say", "industry reports". Name the source and link to it, or drop the claim.

## Older files

The glossary, the other files in this folder and the reports in [docs/research](../research/) were written before these rules, and some of their text breaks them. Do not take that text as a model. Text you add to those files follows the rules.
