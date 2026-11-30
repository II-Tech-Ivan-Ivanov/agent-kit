# Evidence methods: the cheapest test

Read by `startup.validate` when the verdict is NEEDS EVIDENCE and by `startup.record customers`. The
user runs every test; the kit drafts the plan and never sends anything (business-record rule 8).

## Pick the method by the question

| The question the assumption raises           | Method                                                        | Never                        |
| -------------------------------------------- | ------------------------------------------------------------- | ---------------------------- |
| Why do they have it, how bad is it?          | interviews                                                    | a survey                     |
| How many have it?                            | a survey, after interviews named what to count                | interviews read as a share   |
| What do they actually do?                    | usage data, logs, watching them work, a concierge run         | asking them                  |
| Will they pay?                               | a priced test: pre-order, deposit, letter of intent, paid pilot | a survey or "would you pay" |
| Can we build or deliver it?                  | a probe: a throwaway build or a manual run, done for real     | a plan or an estimate        |

## The test card

One assumption per test. Fixed before the test starts, written as the idea file's `Next:` line:

`Next: <method> · pass <mark> · fail <mark> · sample <minimum> · due <YYYY-MM-DD>`

- **pass** and **fail** are both counts or shares ("8 of 20 pre-order"; "3 or fewer"). A result
  between them is inconclusive: a new test or NO-GO, never GO.
- **sample** is the fewest people (or sessions) the result needs; below it the test counts as not
  run. Floors: 5 interviews per segment; 30 answers for any share; enough people shown a priced
  offer that the pass mark is at least 5 of them.
- A mark changed after the test started is a new test, with its own line.

## Interviews

- Who: people with the pain now, plus people who left, chose a rival or kept the workaround. Never
  friends, family or staff. Name them by role and company type only (rule 5).
- 5–7 questions on the past, aimed at the one assumption: "Tell me about the last time …", what they
  tried, what it cost them, who decided, what made them switch. Under each question, why you ask it.
- Never: "would you use / pay for …", "do you like …", a pitch of the idea. Compliments are noise.
- Writes back: one notes file per interview, `docs/business/raw/<YYYY-MM-DD>-interview-<role>.md`,
  for `startup.record customers` to count.

## Surveys

- Only when interviews already named what to count; every question maps to the decision or goes.
- Choose who answers from the goal, not from who is easy to reach; pilot on 3–5 people first.
- Ask what people did in a stated period; number ranges cover every value; "none" and "don't know"
  are their own options.
- Writes back: `asked N · answered n · who · not reached · excluded (why)`, then the counts, through
  `startup.record customers`.

## Experiments and probes

- Shape: "At least <X> of <who> will <act at a cost to them> by <date>". Money, time or data given
  beat stated interest; your own data beats someone else's report.
- Kinds: pre-order or deposit; fake door (an offer page that counts sign-ups, telling each one it is
  not built yet); concierge (deliver by hand to a few); a throwaway probe for "can we build it".
- Writes back: the result as a dated figure with its source (`startup.record`), and the verdict at
  the idea's `Review on:` line (`startup.checkin`).
