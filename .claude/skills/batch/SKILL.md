---
name: batch
description: Orchestrates several issues as grouped PRs, one fresh cloud session per group, from a small orchestrator session that never reads PR noise. Plans the groups for the owner to confirm, tracks them in one issue, starts each group's session with a fixed brief, checks on them cheaply, parks the ones that need the owner, and ends with one report. Run as "/batch <issue numbers or range> [stop after <group>]", e.g. "/batch 48 52-60".
---

# Batch

One session that implements several issues fills its context with PR noise: GitHub notifications, CI comments, review rounds. `/batch` keeps that noise out. This session, the orchestrator, plans and tracks; each group of issues gets its own fresh child session, which builds, reviews and merges its PR under `CLAUDE.md` and reports back in one line, with its details in a comment on the tracking issue. After the owner confirms the plan, the batch runs without questions, overnight if need be. The orchestrator keeps only each child's status until the final report, the way `/visual-verify` keeps only `shot-audit`'s verdict.

Below, `<parent>` is this session's ID (`get_session` with no `session_id`), `<t>` the tracking issue, and each group has a letter (`A`, `B`, …), its issues `#<a>, #<b>`, its first issue `<a>` and its branch `<a>-<slug>`. Write them out literally in every call.

## Rules

- The orchestrator never subscribes to a PR, never reads CI's PR comments or checks, never runs `pr-digest`, and never commits, pushes, reviews or merges. Each child does all of that for its own PR.
- Events come from the children: each one reports its PR number, a park, a resume and its merge with `send_message`. The orchestrator infers none of them, except what a check-in finds: a merged or closed PR, or a child that is blocked, goes on after a block, or has stopped. Its own check-ins are a safety net that reads only `get_session` (`status_bucket`) and, for an idle or parked child with a PR, that PR's state from one search with no PR body.
- From the tracking issue's comments it reads only the children's reports: comments by `alexhu98` whose first line is `<!-- batch-report <group> -->`, the latest one per group. The repo is public, so any other comment is ignored, marker or not: `gh api 'repos/alexhu98/thunar/issues/<t>/comments?per_page=100' --jq '.[] | select(.user.login == "alexhu98" and (.body | startswith("<!-- batch-report "))) | .body'` (and `&page=2` when there are 100).
- Where a step names `issue_read` or `issue_write` and the session has no such tool, use `gh api`: `repos/alexhu98/thunar/issues/<n>` to read, `-X POST repos/alexhu98/thunar/issues -f title=… -F body=@<file>` to create, and `-X PATCH repos/alexhu98/thunar/issues/<n>` with `-F body=@<file>` or `-f state=closed -f state_reason=…` to update.
- Groups run one at a time, in the plan's order. Two groups run at once only when the confirmed plan says they touch disjoint files and don't depend on each other.
- A parked child's question goes in the report, not to the owner at once, and holds up only the groups that depend on it. The owner answers in this session, and the orchestrator passes each answer to that child with `send_message`, quoting the owner's words. An answer that grants a permission (for example a `CLAUDE.md` edit the permission check refused) has to be given in the child's session, so the report says so and links it: `https://claude.ai/code/<session>`.
- Never start an issue the plan doesn't list, and never start any group before the owner has confirmed the plan.

## Arguments

- Issue numbers and ranges: `48 52-60`, `#56 #66`. Issues and PRs share numbers, so skip numbers that are PRs (`issue_read` shows `pull_request`) and closed issues, and say which.
- `stop after <group>` (optional): the stop point. The owner can also give it when confirming the plan.
- `check-in #<t>`: a check-in (step 4), not a new batch. Read the tracking issue `#<t>` (`issue_read get`, the body only) to rebuild the state (every row and the `Check-in:` and `Ended:` lines), then go straight to step 4's check-in.

## 1. Plan

Read each open issue (`issue_read get`) and its comments where the body points to them. For each, note the files it would touch, the issues it says it depends on (`after #52`, `Depends on #`), and whether it changes Thunar's code (a `verify/<n>.sh` and screenshots) or only CI, skills and docs.

Group them: issues that touch the same files or depend on each other go in one group, or in consecutive groups in dependency order. Keep a group to one PR a reviewer can follow, usually one to three issues. Print one table:

```
Group | Issues   | Branch          | Touches                         | After | Code?
A     | #52 #53  | 52-review-skip  | .github/workflows/review.yml    | -     | no
B     | #56 #66  | 56-fewer-jobs   | .github/workflows/*, scripts/   | A     | no
```

Under it: how many PRs that is (each runs CI's build, verify, review and explainer jobs, so it costs CI minutes), which groups could run in parallel, and any issue left out and why. Then list, per group:
- each choice the issues leave open that would change the result, with its default (the recommended option), after checking that the issue, the code, the docs or an earlier answer doesn't settle it;
- each likely showstopper under `CLAUDE.md`'s "Choices and stops", such as a `CLAUDE.md` edit or an upstream merge, since that group will probably park.

Confirming the plan accepts the defaults. It also allows the orchestrator to archive a failed child and replace it once (step 4). Then end the turn with one "**What I need from you**" question, in `CLAUDE.md`'s format, such as: `1. Run the plan with these defaults (recommended) 2. Stop after group A 3. Change the groups or a default (say how)`. Don't go on until the owner answers. It is the batch's only question until the report.

## 2. Track

Open the tracking issue with `issue_write` in `alexhu98/thunar`:
- Title: `Batch: #<a>, #<b>, …` (every issue in the plan).
- Body: the confirmed table, then one checklist row per group, the stop point if there is one, `Orchestrator: <parent>`, `Check-in: -` and `Ended: no`.

A row: `- [ ] A: #52 #53 | branch 52-review-skip | session - | PR - | state: waiting | notes: <the group's brief notes and confirmed defaults, or ->`. The states:
- `waiting`: not started. `held by <group>` in the notes says which group holds it up.
- `working`: its child is running.
- `blocked`: its child waits on something only the owner can answer in that session, such as a permission prompt.
- `parked`: its child left a question, or failed twice. The notes say which.
- `merged`: done, and the row is ticked.
- `skipped`: done without a merge, because the owner said so.

The notes also record `replaced: <old session>` once a child has been replaced and `nudged` once it has been told to go on, until it reports `resumed` or is seen working. `Check-in:` holds the pending check-in's `trigger_id`, or `-`.

The body is the batch's state. Update it with `issue_write update` whenever a row changes. A check-in that has lost the conversation rebuilds from it.

## 3. Run

For each group in order, start its child with `create_session`, with `source_url` `https://github.com/alexhu98/thunar`, a `title` of `Batch <t> group A: #52 #53`, and this brief as the `prompt`, filled in for the group:

> Implement GitHub issues #<a> and #<b> of alexhu98/thunar together in one PR. Read the issues and CLAUDE.md first, and follow CLAUDE.md fully, including the pr-digest agent and the "Choices and stops" rules. Keep this session's context small, as CLAUDE.md's Context section says. Ignore the claude/… branch this session is assigned. Create branch `<a>-<slug>` from `origin/main`, push from it, and open the PR into main with `Closes #<a>` and `Closes #<b>` (or `Refs` for an issue it does only part of). Add `explainers/<a>-<slug>.html` with the explainer skill, and a stamped narration (`make-video.py stamp <a>`, with CHROME set to the Playwright headless shell). Add `verify/<a>.sh` only if the change touches Thunar's code. Before the first push, run the local review as CLAUDE.md's Context section says. After each CI run that took shots, run `/visual-verify pr:<n>` and post its comment, as CLAUDE.md says. If build and verify ran `No code changed`, follow CLAUDE.md's rule for that. The owner has confirmed the plan, so don't ask a round of questions before you start: the choices it settled are <defaults, or "none">. Squash-merge your PR yourself when the CLAUDE.md merge rule allows it, and park it when "Choices and stops" says so; decide everything else yourself. Before you report `merged` or `parked`, post your final report as a comment on issue #<t>: first line `<!-- batch-report <group letter> -->`, then the PR, your S entries, your C entries, your follow-ups and, when parked, each question with lettered options, the recommended one as A. Post it again in full if you go on and finish later, since only your latest one counts. Write `none` for an empty list. When you park, add `[waiting] ` to the start of this session's title (`set_session_title`), unsubscribe from the PR and end the turn, with no check-ins of your own: the owner's answer comes from your parent session, or from the owner here when it grants a permission. When you go on, remove that prefix, subscribe again, check the PR's state through pr-digest and report `resumed`. Report to your parent session `<parent>` with `send_message`, in one line starting with `batch <t> group A:`, when you open the PR (`opened #<n>`), when you park it (`parked #<n>`, or `parked` with no PR), when you go on after that or a restart (`resumed`), and when the PR is merged (`merged #<n>`). Don't start any other issue. Stop once the PR is merged or parked.

Add the group's notes from its row after "together in one PR" (e.g. "plus #58 only if its version-stamp blocker is solved", or what an earlier group already changed). Record the returned session ID in the row.

Set its state to `working`, make sure a check-in is pending (step 4) and end the turn. A group may start only when all of these hold:
- it isn't after the stop point's group in the plan, if there is a stop point;
- every group before it in the plan is `merged`, `blocked`, `parked`, `skipped` or itself held up by one of those, or the plan runs it in parallel with them;
- every group its `After` names is `merged`, or is `skipped` and the owner has said this one may start anyway (record that in its notes);
- it touches none of the files a `working`, `blocked` or `parked` group touches, by the plan's `Touches` column.

A group held up only by a working, blocked, parked or skipped one stays `waiting`, with `held by <group>` in its notes, and the next group that may start does. It starts once what holds it up is merged, or, when that is a skipped group its `After` names, once the owner says it may start anyway.

When the owner skips a group and it has a session, first archive it (`archive_session`), so it can't push or merge any more, and tell them; its PR and branch stay. Check with `get_session` that it is archived; if it isn't, tell them to stop it there, and set its state to `parked`, with `skip requested, still running` in the notes, instead of `skipped`. While that note stands, only a merge changes the row, whatever another step says: don't message or replace its child. Retry the archive at each check-in and each message from the owner, and set `skipped` once it is archived. Then, with a PR in the row, run step 4's PR search: a merged one is handled as `merged #<n>`. In every other case an archived or never started group's state becomes `skipped`, and you ask in "What I need from you" whether each group whose `After` names it should start anyway; each one the owner declines is skipped the same way. Then start the groups that may now start.

## 4. Watch cheaply

The children report their own events; the orchestrator records them. Check-ins only catch a child that stopped without reporting.

**A child's message** (`batch <t> group A: …`), handled once, since each message arrives once. None of them changes a `skipped` row.
- `opened #<n>`: record the PR number in the row and set the state to `working`.
- `parked #<n>`: record the PR number and set the state to `parked`, then start the groups that may now start (step 3). Don't ask the owner yet: the question goes in the report.
- `resumed`: set the state to `working` and remove `nudged`.
- `merged #<n>`: record the PR number, tick the row and set the state to `merged`. Then start the groups that may now start.

**A `<child-session-event>` turn** (the child's turn failed or its worker restarted): read `get_session <child>`. If its `status_bucket` is `failed` and its row is `working` or `blocked`, replace the child as below. If its row is `blocked` and the `status_bucket` is neither `blocked` nor `failed`, set the state to `working` and make sure a check-in is pending. Otherwise leave it to the child's messages and the next check-in.

**A check-in**, the safety net. `send_later` 45 minutes out with the message `/batch check-in #<t>`, its `trigger_id` stored in the `Check-in:` line. A check-in turn first sets that line to `-`, since it has fired; any other value is pending, even past its time, because a check-in waits while another turn runs. Only one is ever pending: to schedule one, `delete_trigger` the stored one if there is one, then store the new one. On a check-in, read `get_session <child>`'s `status_bucket` for each `working` or `blocked` row:
- `working`: set the state to `working` and remove `nudged`. A working child is never flagged; the owner sees it in their session list.
- `review_ready` or `completed`: with a PR in the row, read that PR's state with one search that returns no body, `gh api -X GET search/issues -f q='repo:alexhu98/thunar is:pr head:<a>-<slug>' --jq '.items[] | select(.number == <n>) | "\(.state) \(.pull_request.merged_at)"'`. Merged is handled as `merged #<n>`. Closed unmerged sets the state to `parked`, with `PR #<n> closed unmerged` in the notes. Otherwise the child is idle with its work unfinished: set the state to `working`. It may be waiting for CI, so the first time, send it one message (`batch <t>: check your PR and go on. Report resumed now, even if you're only waiting for CI, or parked`) and add `nudged` to its notes; if it is idle again at the next check-in with no message in between, replace it.
- `blocked`: with a PR in the row, run that search first and handle a merged or closed one as above. Otherwise set the state to `blocked` and start the groups that may now start.
- `failed`: replace it.

For a `parked` row with a PR, run the same PR search and handle a merged one as `merged #<n>`. Do nothing else for a parked row.

**Replacing a child**, once per group. With a PR in the row, run the PR search above first: a merged or closed one is handled as in a check-in, with no replacement.
1. Read why it stopped: `list_events` with `kinds` `["result"]` and `limit` 100, the last result only. If it names a usage limit, don't replace it: set the state to `working` and make sure a check-in is pending. On a check-in, also send it one message to go on; on a `<child-session-event>`, send nothing, since a message that fails at once would bring the same event back.
2. If the row's notes already say `replaced`, set the state to `parked`, with `failed twice: <reason>` in the notes, and start the groups that may now start.
3. Otherwise archive the old child (`archive_session`), so it can't push any more, and check with `get_session` that it is archived. If it can't be archived, park the group instead, with `can't archive <session>` in the notes, and, when the owner's answer asked for the new child, tell them to stop the old one there.
4. Start a new child with the same brief, plus: `An earlier session of this group stopped. Continue from its work: fetch branch <a>-<slug> if it exists and use it instead of creating it, use PR #<n> if there is one, and count the fix attempts already in its commits. Carry into your final report the choices and unfixed findings its commits, PR description, explainer and latest batch-report comment on #<t> record.` Record the new session, put `replaced: <old session>` in the notes in place of any `nudged`, set the state to `working` and make sure a check-in is pending.

After any wake, start the groups that may now start (step 3), then update the tracking issue's body if a row or the `Check-in:` line changed. Keep a check-in pending while any row is `working`, and none otherwise. After the report, a `blocked` child needs no check-in: once answered, it goes on by itself, and its next message (or its failure event) wakes this session. Handle that as above, which schedules a check-in again when the row becomes `working`.

Go to step 5 when no row is `working` and no group may start, or when the owner says to end the batch. After a report, go there again only when a row's state has changed since, or the owner ends the batch.

A check-in is one `get_session` per child, plus one search for an idle, blocked or parked child with a PR. Apart from the last result of a stopped child, never read a child's transcript or CI's comments.

**The owner's answers** arrive here, before or after the report. On any message from the owner, first run the PR search for each `blocked` or `parked` row with a PR, since the owner may have merged or closed it by hand, and handle the result as in a check-in. When the owner says they closed a PR themselves, skip the group (step 3) instead of passing that on. Pass each other parked group's answer to its child and set its state back to `working` at once, so check-ins watch it again; set a `blocked` one to `working` when the owner says they answered in its session. A group that failed twice or whose child was archived gets a new child instead, by steps 3 and 4 of "Replacing a child", and its brief also quotes the answer. Schedule a check-in, go on with step 4, start the groups that were held up as they become free, and report again at the end.

## 5. Stop

When no row is `working` and no group may start (every group merged, skipped, blocked, parked, held up or past the stop point), or when the owner says to end the batch:
1. When no row is `working`, delete the pending check-in, if there is one (`delete_trigger` with its `trigger_id`), and set `Check-in:` to `-`.
2. Read the children's reports from the tracking issue (see "Rules").
3. Update the tracking issue's body (each row's PR, state and tick), and post the report below on it as a comment.
4. Close it (`issue_write` with `state: closed`) when no row is `working`, `blocked` or `parked` and either every group is `merged` or `skipped` or the owner ended the batch: `state_reason: completed` when any group merged, otherwise `not_planned`. In every other case leave it open.
5. Report.

When the owner ends the batch, set `Ended: yes` in the tracking issue's body before the steps above. From then on no group starts and no child is replaced, whatever another step says: where one would be replaced, set its row to `parked` with the reason in the notes, and, when it failed, archive it as step 3 of "Replacing a child" says and note `child archived` once it is. An idle one isn't archived, since it may only be waiting for CI and can still finish. The one exception is a new child the owner's answer to a parked question asks for. Don't ask whether a held-up group should start anyway. The rest of step 4 goes on, check-ins included, while a row is `working`; once none is, do this step once more.

## Report

One message, the same as the comment, in this order:
1. One line: `batch #<t>: <m> of <k> groups merged (PRs #…)`.
2. Each group not merged: still working, blocked, parked, held up, skipped or not started, and why.
3. One S series and one C series across the batch, in the format of `CLAUDE.md`'s "Choices and stops". Every child starts at S1 and C1, so renumber them, and name the PR in each entry. Only these numbers count in this session. A child that merged or parked with no report comment gets the line `no report from group X`, never "no choices made".
4. "**What I need from you**": the parked questions (for a `blocked` child, the link to its session and a reply such as "1. Answered there"), each parked PR's question with a last option "I merged or closed it myself", then the follow-ups to open or drop, in one numbered series with lettered options, the recommended one first as A, so one reply such as "1A 2B" answers them all.

The owner's reply to a label follows "Choices and stops". For `undo C3` or `fix S2`, pass it to the child while its PR is open, and open an issue once it has merged; the orchestrator never edits code.
