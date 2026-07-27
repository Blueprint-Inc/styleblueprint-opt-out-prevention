# The Auto-Rest Playbook: Suppress Decile 10

This is the operating procedure for auto-rest - the part of SOOP that actually retains subscribers. The [methodology](methodology.md) explains why the practice works; this document explains how to run it. Every step here is implementable in any ESP that offers custom fields (or tags), segmentation, and automation rules. Nothing requires a specific platform.

The loop, end to end:

1. Score eligible subscribers on a regular cadence and assign risk deciles.
2. Sync deciles into your ESP.
3. Exclude decile 10 from sends via your ESP's own segmentation.
4. Release rested subscribers when risk recedes or a cooldown expires.
5. Measure with point-in-time deciles, and watch the entry/exit ratio.

## 1. Score on a cadence, rank with NTILE(10)

Run the scoring query on a regular cadence - we score daily, and daily is the recommendation, because the release half of the loop depends on scores refreshing while a subscriber is rested. Weekly works as a starting cadence; monthly is too slow for the feedback loop to self-correct.

Each scoring run:

- computes the 23 model features for every eligible subscriber as of the scoring date,
- applies the trained model to get a predicted opt-out probability, and
- assigns deciles with `NTILE(10) OVER (ORDER BY predicted_probability)` across all eligible subscribers, so decile 10 is the riskiest tenth.

Schedule scoring and the ESP sync (step 3) so fresh deciles land in your ESP *before* your daily send goes out. A suppression that arrives after the send suppressed nothing.

### Deciles are relative - read this twice

`NTILE(10)` ranks subscribers against each other, not against an absolute risk threshold. Decile 10 is always the riskiest 10% of your eligible list - by definition, every time, no matter how healthy the list is.

That means "suppress decile 10" is a **volume decision, not a risk-threshold decision**. You are choosing to rest a fixed 10% of your eligible list on every cycle. If your list is in great shape, decile 10 still exists and you are still resting your relatively riskiest tenth - subscribers whose absolute risk may be modest. That is not a bug in the method, but it is something to walk into with open eyes:

- The self-correcting loop keeps the *membership* of decile 10 rotating: rested subscribers' fatigue decays, their scores drop, and other subscribers rotate in. Rest volume stays ~10%; the individuals change.
- If a fixed 10% is more rest volume than your business can accept, the honest adjustment is to change the action (rest decile 10 less aggressively, or rest deciles 9-10 on reduced frequency instead), not to pretend the decile boundary is an absolute risk line.
- Conversely, do not read a full decile 10 as "10% of our list is about to churn." It is 10% because you asked for tenths.

## 2. Eligibility: decile 0

Subscribers with **fewer than 3 sends in the last 90 days** are ineligible for scoring. There is not enough send-response signal to rank them, and including them would distort the decile boundaries for everyone else. In our implementation they carry decile 0.

Decile 0 means *unscored*, not *safe* and not *suppressed*. These subscribers keep receiving mail normally; once they accumulate 3 sends inside a 90-day window, they enter the eligible population and get a real decile on the next scoring run. This is also the natural on-ramp for brand-new subscribers - they mail normally through their welcome period and become scoreable a few weeks in.

## 3. Enforcement lives in your ESP, not in your warehouse

The model layer never blocks a send. The warehouse scores and ranks; your ESP enforces. This division is deliberate:

- Your ESP is already the system that decides who receives each send. Adding a second gatekeeper in the data layer creates two places for send logic to disagree.
- Marketers can see and override the suppression in the tool they already work in, without a data team in the loop.
- If the scoring pipeline breaks, sends degrade to "no suppression" rather than "no email" - the failure mode is the status quo, not an outage.

The wiring is two pieces:

1. **Sync the decile to the ESP** - for example, a custom field in your ESP (ours is ActiveCampaign; any platform with a writable contact field or tag works). After each scoring run, push the new decile value for every subscriber whose decile *changed* - syncing only changes keeps the daily API volume small. Push subscribers entering decile 10 first, so that if a sync run is interrupted, the suppressions - the changes that protect subscribers - landed before anything else. On release-heavy days, invert the priority and push releases first, so freed subscribers make it back in before your next send.
2. **Exclude decile 10 in the send path** - a segment or automation condition of the form `risk_decile is not '10'` on your regular sends. That single exclusion is the entire enforcement mechanism.

One deliberate scope note: apply the exclusion to your *regular* cadence sends. Transactional email and explicitly requested messages should not be suppressed - the subscriber asked for those.

## 4. Release rules

A rest must end. Auto-rest without reliable release rules is just churn with extra steps - you have silenced the subscriber instead of losing them, which only counts as a win if they come back. Three release paths run concurrently:

- **Natural release (the main path).** Rested subscribers keep getting scored on every cycle. Because sends to them have stopped, their fatigue features decay, their predicted probability falls, and they drop out of decile 10 on their own - typically within one or two scoring cycles. The next sync pushes their new decile to the ESP and the exclusion no longer matches them. No timer, no manual step.
- **Cooldown auto-release (the backstop).** A subscriber whose engagement decay outweighs their fatigue relief can stay stuck in decile 10. Track consecutive days at decile 10, and after a cooldown - **30 days in our implementation** - force the subscriber to a neutral mid-scale decile so they re-enter sends. If they climb back to decile 10 afterward, the cycle repeats; the practical effect is that even the stickiest high-risk subscriber gets roughly a once-per-month touch instead of permanent silence.
- **Re-engagement release.** Any genuine engagement while rested - a site visit, a click on a transactional message, anything your feature set can see - pulls the score down and accelerates the natural release. This is one reason send-independent features (the site-behavior tier) earn their place: they let a rested subscriber demonstrate they still care.

## 5. VIP protection

A ranking model will sometimes put one of your best subscribers in decile 10 - usually a formerly hyper-engaged reader whose activity is falling fast. These subscribers deserve gentler handling than the standard suppression, both because the signal may be a temporary life event rather than looming churn, and because they are exactly who you least want to get wrong.

Give your top engagement tier (in our implementation, subscribers at the maximum engagement score) a **cooling treatment** instead of open-ended suppression:

- **Trigger on decline, not on the model alone.** We flag a VIP for cooling when their click-day velocity drops more than 70% month over month *and* they have had at most 3 click days in the last 30 days - a sharp, sustained fall, not one quiet week.
- **Rest in short, bounded windows.** A cooling VIP is rested only until the end of the current week, then re-evaluated: still declining, they cool for another window; re-engaged, they release immediately and their cooling state resets.
- **Cap the cycles.** After a maximum number of consecutive cooling windows (3 in our implementation), stop overriding and let the model's natural score stand. Cooling is a circuit breaker, not a parallel suppression system.
- **Release before you send.** Sequence the sync so that VIPs coming off cooling reach the ESP before the next scheduled send - the whole point is that your best subscribers miss as little as possible.

Mechanically, cooling can ride the same decile-10 field and the same ESP exclusion as regular suppression - the difference is entirely in the entry and exit rules, so it costs no additional segments or automations.

## 6. Measurement discipline

Two habits keep the reporting honest. Skip them and you will draw confident, wrong conclusions.

### Never join current deciles to past sends

The single most tempting analysis error: "how many decile-10 subscribers received yesterday's campaign?" answered by joining yesterday's send log to *today's* scores. This badly overstates leakage, because scores move daily - many subscribers enter decile 10 the day *after* a send (the send itself pushed their fatigue up). Joining current scores backward in time counts those as suppression failures when they were nothing of the sort.

The correct method is **point-in-time reconstruction**: for each send event, recover the decile the subscriber held *at send time*. Keep an append-only history of decile changes (subscriber, old decile, new decile, changed-at timestamp), and for each send take the latest change at or before the send date. Leakage is then "sends that went to a subscriber who was decile 10 *when the send happened*" - the only version of the number that means anything. In production we treat a campaign as worth investigating when its point-in-time decile-10 share exceeds 1%.

### Watch the entry/exit ratio

Track, per scoring cycle, how many subscribers *enter* decile 10 versus how many *exit* (by any release path). The ratio of entries to exits is the health gauge of the whole loop:

- **Roughly 0.7 to 1.3 is healthy** - the rested population is turning over, which is exactly what a self-correcting loop looks like.
- **Persistently above ~1.3** - subscribers are entering faster than they release. The loop is jamming: check that your ESP exclusion is actually firing (leakage keeps fatigue high), that scoring is running on schedule, and whether a cadence increase upstream is pushing more of the list into risk.
- **Persistently below ~0.7** - the rested population is draining. Fine if your list is genuinely healing; worth checking that scoring inputs have not gone stale (a frozen feature pipeline releases everyone and flags no one).

Alongside the ratio, keep an eye on the average consecutive days subscribers spend at decile 10. If that number trends toward your cooldown limit, the natural-release path is weakening and the backstop is doing the work - a sign to investigate the feature pipeline rather than a state to accept.

### Measuring the payoff

The outcome metric for the practice as a whole is the campaign unsubscribe rate, compared before versus after adoption on a like-for-like basis - same send types, unsubscribe source held constant. Beware aggregate comparisons across periods where your data sources or list composition changed; they will manufacture impressive, meaningless deltas. Our measured production results, and the methodology behind them, are published in this repo's results section (`docs/results.md`).
