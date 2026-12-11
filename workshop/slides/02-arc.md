# The arc

One codebase and one story for the whole session: eShop, the .NET reference shop, pinned at one commit.

::: notes
eShop is a copy of dotnet/eShop at commit f75cb1d. It does not follow upstream, so an upstream change cannot break a lab. Hands-on work stays in the Catalog API, the Ordering API and the web app. The MAUI client, the hybrid app and the AI chat are outside it.
:::

## The greenfield ticket

- One ticket adds a small new service inside eShop's AppHost, for example a Reviews API.
- It starts the session on something small and new.
- It takes about 15 minutes. It does not need to be finished.

::: notes
The greenfield ticket gets everyone's hands on Copilot and the AppHost before the lanes start. Some people will finish it and some will not, and that is fine, because nothing later depends on it.
:::

## The brownfield checkpoint

- After the greenfield ticket everyone moves to the same prepared checkpoint.
- It is the pinned eShop snapshot plus what each lab lists under "What the checkpoint provides": issue forms, state labels, seeded tickets and changes, and the supplied deterministic checks.
- An unfinished greenfield build never blocks a later lab.

::: notes
From here on, every lab starts from the checkpoint. A sample becomes active when you copy it to .github/agents or .github/skills, where Copilot finds it. Committing is your choice. No lab depends on your git history.
:::

## Lane by lane

- Each lab builds one lane's machinery and then plays the trigger on seeded work.
- No lab needs one ticket to pass through every lane.
- The workshop does not repeat the whole SDLC at each maturity step.
- Hands-on work is concentrated in Intake, Specification, Build and Review. Deploy and Operate have shorter labs.

::: notes
The seeded work in each lab is chosen to show that lane's decisions. A ticket that came out of your Intake lab does not have to be the one you specify or build.

The instructor demonstration is where one ticket goes through every lane, on real triggers. It can go at the start, in the wrap-up, or wherever fits the group.
:::

## The time envelope

| Area | Core minutes |
| --- | ---: |
| Setup and orientation | 10 |
| Greenfield introduction | 15 |
| Intake | 25 |
| Specification | 25 |
| Build and Review, including verification of the unit | 35 |
| Deploy and Operate | 25 |
| Wrap-up and next steps | 15 |

150 minutes of core, plus an optional 30. This is a planning envelope, not an agenda.

::: notes
Each delivery runs differently, so treat the minutes as a budget. If a group spends longer in Intake, take it out of somewhere else and say where.

The optional 30 minutes deepen Deploy and Operate: the Azure walkthroughs, live alert routing and the preventive monitor.

There is no assessment and no completion threshold. Spend your time where you learn most.
:::
