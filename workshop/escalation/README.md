# Escalation

## When an activity escalates

An invalid answer, exhausted retries or inconclusive recovery needs a person. The ticket pauses on `escalate to human`.

## The record

| Field | Example |
| --- | --- |
| What happened | Checkout stayed blank. |
| What was tried | Restored the verified snapshot and repeated the two-product probe. |
| Decision needed | Inspect the screenshot and choose a safe release. |

## Who is told

The local tracker records a comment. [codeowners.md](../../codeowners.md) contains placeholder email addresses for hosted notifications.

## Limits

People own [limits.yml](limits.yml). A zero retry limit still allows the first attempt.

## Resume by relabel

After correcting the cause, replace the escalation label with the activity's trigger. The [eligibility check](eligible.sh) refuses a ticket while the escalation label remains. [Operate](../operate/README.md) records failed recovery separately for manual intervention.

## needs-info is not an escalation

`needs-info` asks the reporter to clarify an incomplete request. Escalation asks the owner to make a decision.

## Hosted email

The optional [workflow](hosted/escalation-email.yml) uses `ESCALATION_SMTP_URL`. Keep credentials in Actions secrets.
