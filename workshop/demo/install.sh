#!/usr/bin/env bash
# Run only in a dedicated demo repository.
set -eu
mkdir -p .github/{agents,skills,instructions}
cp workshop/intake/triage/samples/triage.agent.md workshop/intake/classification/samples/classification.agent.md \
  workshop/specification/spec-writing/samples/spec-critic.agent.md workshop/build/implementation/samples/implementation.agent.md \
  workshop/review/review/samples/candidate-review.agent.md .github/agents/
cp -R workshop/specification/spec-writing/samples/to-spec workshop/build/implementation/samples/implementation-config .github/skills/
cp workshop/review/review/samples/review.instructions.md .github/instructions/
cp workshop/review/review/samples/required/* workshop/review/review/checks/required/
cp workshop/demo/workflows/*.yml .github/workflows/
