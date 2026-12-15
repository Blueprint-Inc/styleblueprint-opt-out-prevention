# Datasheet: SOOP Reference-Fit Training Data

This document follows the shape of Gebru et al., ["Datasheets for Datasets"](https://arxiv.org/abs/1803.09010) (2021). It describes the training data behind the published [reference fit](reference-fit.json) and [model card](model-card.md) - statistically, not row by row. The raw data is not distributed; this datasheet is the **data information** that stands in for it (see "Distribution" below). All figures derive from the maintainers' banked export harness (the v2.0.0 reference-fit export, generated 2026-12-14, aggregates banked behind a k-anonymity floor of 1,000).

## Motivation

The dataset exists to train one model for one purpose: ranking subscribers by their likelihood of unsubscribing within 30 days, so the [auto-rest playbook](../docs/playbook.md) can rest the riskiest slice of the list before they leave. It was created by the StyleBlueprint maintainers from the production email audience, for production use; the reference fit trained on it is published so adopters can verify their own implementation of the [methodology](../docs/methodology.md).

## Composition

- **Instances:** feature snapshots of email subscribers. Each row is one subscriber as of one monthly snapshot date - the 21 features of the [feature dictionary](../docs/features.md), computed over windows counting backward from that date, plus the label.
- **Scale:** **808,889 training rows** - roughly ~809K training rows (4 monthly snapshots of a ~200K-contact list). A further **162,476 rows** form the held-out evaluation split (contact-level deterministic hash, ~20% of contacts, all of a subscriber's snapshots on one side).
- **Label:** `unsubscribed_in_30d` - did this subscriber unsubscribe within 30 days of the snapshot date?
- **Class balance:** **14,228 positive rows**, a positive rate of **1.76%**. Unsubscribing is rare; this imbalance is why the model trains with automatic class weighting (and why its raw probabilities are inflated - see the [model card](model-card.md)).
- **Multiple rows per subscriber, by design:** a subscriber active across the window appears once per snapshot, giving the model examples of the same person at different fatigue and engagement states.

### Date range

The training window is 4 monthly snapshots, each pairing a 90-day feature lookback with a 30-day label window - together spanning roughly the 120 days preceding the export date of 2026-12-14.

### Categorical composition (k-bucketed)

> **Reading the counts:** each cell publishes both **training rows** (`n_rows` - contact-snapshots, up to 4 per subscriber) and **distinct contacts** (`n_contacts`). The k-anonymity floor's enforcement unit is distinct contacts: the training SQL keeps a categorical level only when at least 1,000 distinct subscribers carry it, and levels below that floor are bucketed into `other` before anything is trained or exported. If the residual `other` bucket itself contains fewer than 1,000 distinct contacts, secondary suppression folds the smallest kept level into `other` so every published cell clears 1,000 distinct contacts. Row counts can clear 1,000 while contact counts would not - the floor is asserted on contacts.

The four categorical features, as distributed across the 808,889 training rows. **The k-floor is already applied**: every cell below describes a group of at least 1,000 people. Level names are our production taxonomy - your own list will have its own.

#### `acquisition_source`

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `retention_com` | 412,703 | 119,912 | 51.0% |
| `activecampaign` | 394,143 | 102,964 | 48.7% |
| `other` | 2,043 | 1,457 | 0.3% |

#### `email_domain_category`

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `gmail` | 272,396 | 78,097 | 33.7% |
| `yahoo` | 179,008 | 48,116 | 22.1% |
| `other` | 160,528 | 44,562 | 19.8% |
| `outlook` | 70,612 | 19,114 | 8.7% |
| `aol` | 64,249 | 17,394 | 7.9% |
| `isp` | 50,458 | 13,649 | 6.2% |
| `apple` | 11,638 | 3,401 | 1.4% |

#### `dma`

The market/region distribution reads like the regional-publisher story in the [feature dictionary](../docs/features.md): the covered Southern markets dominate the named levels, and the long tail of small markets lands in `other`.

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `other` | 255,631 | 70,694 | 31.6% |
| `unknown` | 131,169 | 36,678 | 16.2% |
| `Nashville-Davidson--Murfreesboro--Franklin TN` | 86,440 | 23,183 | 10.7% |
| `Memphis TN-MS-AR` | 53,421 | 14,053 | 6.6% |
| `Birmingham-Hoover AL` | 37,389 | 9,454 | 4.6% |
| `Louisville/Jefferson County KY-IN` | 30,696 | 8,234 | 3.8% |
| `No DMA` | 21,012 | 5,661 | 2.6% |
| `Atlanta-Sandy Springs-Roswell GA` | 15,660 | 5,068 | 1.9% |
| `Atlanta-Sandy Springs-Alpharetta GA` | 15,260 | 4,722 | 1.9% |
| `Birmingham AL` | 14,489 | 4,402 | 1.8% |
| `New York-Newark-Jersey City NY-NJ` | 12,043 | 4,205 | 1.5% |
| `Dallas-Fort Worth-Arlington TX` | 14,152 | 3,929 | 1.7% |
| `Data Center` | 13,579 | 3,755 | 1.7% |
| `Chicago-Naperville-Elgin IL-IN` | 11,819 | 3,345 | 1.5% |
| `Charlotte-Concord-Gastonia NC-SC` | 10,013 | 2,793 | 1.2% |
| `Washington-Arlington-Alexandria DC-VA-MD-WV` | 9,060 | 2,556 | 1.1% |
| `Los Angeles-Long Beach-Anaheim CA` | 7,558 | 2,208 | 0.9% |
| `Houston-Pasadena-The Woodlands TX` | 6,099 | 1,712 | 0.8% |
| `Philadelphia-Camden-Wilmington PA-NJ-DE-MD` | 5,719 | 1,616 | 0.7% |
| `St. Louis MO-IL` | 5,334 | 1,548 | 0.7% |
| `New York-Newark-Jersey City NY-NJ-PA` | 5,894 | 1,500 | 0.7% |
| `Miami-Fort Lauderdale-West Palm Beach FL` | 5,091 | 1,466 | 0.6% |
| `Knoxville TN` | 4,989 | 1,408 | 0.6% |
| `Detroit-Warren-Dearborn MI` | 4,567 | 1,278 | 0.6% |
| `Tampa-St. Petersburg-Clearwater FL` | 4,428 | 1,224 | 0.5% |
| `Boston-Cambridge-Newton MA-NH` | 4,175 | 1,185 | 0.5% |
| `Chicago-Naperville-Elgin IL-IN-WI` | 4,585 | 1,165 | 0.6% |
| `Orlando-Kissimmee-Sanford FL` | 3,762 | 1,094 | 0.5% |
| `International` | 3,849 | 1,076 | 0.5% |
| `Jackson MS` | 3,809 | 1,058 | 0.5% |
| `Cincinnati OH-KY-IN` | 3,740 | 1,044 | 0.5% |
| `Phoenix-Mesa-Chandler AZ` | 3,457 | 1,019 | 0.4% |

Two housekeeping notes on this table: some markets appear under two vintages of their official name (for example the two Atlanta and two New York levels) because the upstream geography reference changed naming conventions across the window, and `Data Center` marks addresses whose activity geolocates to hosting infrastructure rather than a residence.

#### `inbox_placement_state`

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `Inbox` | 246,838 | 86,562 | 30.5% |
| `no_event` | 305,587 | 86,402 | 37.8% |
| `Unknown` | 169,469 | 60,320 | 21.0% |
| `NA` | 74,987 | 44,364 | 9.3% |
| `Spam` | 10,093 | 5,168 | 1.2% |
| `AtRisk` | 1,915 | 1,325 | 0.2% |

Note the shape: `no_event` and `Inbox` account for the majority of rows, and `AtRisk` now crosses the 1,000-contact floor on its own. "Never measured" (`no_event`) is modeled as its own explicit level rather than as missing data - see the [feature dictionary](../docs/features.md).

## Collection

All data is collected in the ordinary operation of the publishing business; nothing was gathered for model training that was not already gathered to send email.

- **First-party email engagement** - sends, opens, clicks, and subscription status changes recorded by the ESP for our own list.
- **Point-in-time RFV engagement score** - computed strictly as of each snapshot date from historical engagement score snapshots (never from current-day status) to prevent post-unsubscribe target leakage.
- **AudiencePoint** - the data partner's cross-platform engagement score and inbox-placement events, feeding the optional AudiencePoint tier.

## Preprocessing

- **Eligibility filter:** subscribers with fewer than 3 sends in the 90-day window are unscoreable and excluded from the ranked population (they carry score 0 / decile 0 - *unknown*, not *safe*). Terminal statuses (unsubscribed, bounced) are likewise not eligible feature rows; an unsubscribe inside a snapshot's label window is what makes that snapshot a positive example.
- **Rate capping and early-tenure indicator:** `click_rate_30d`, `click_rate_90d`, and `open_rate_30d` are capped at `1.0` (eliminating multi-open/multi-click outlier distortion from privacy proxies and mail scanners), `click_rate_decay` is capped at `5.0`, and `is_new_subscriber_30d` flags subscribers with `0 <= subscriber_tenure_days < 30`.
- **k-anonymity bucketing:** for the published artifacts, every categorical level with fewer than 1,000 distinct contacts in the training window was collapsed into `other` *before training* (with secondary suppression when the residual `other` bucket would otherwise fall below 1,000 distinct contacts), so no published coefficient or distribution cell describes a group smaller than the floor.
- **Missing-data conventions:** rate features are NULL (missing), not zero, when the denominator is zero; a subscriber with no placement event carries the explicit `no_event` level and a fixed sentinel recency rather than NULL. Both conventions are defined per feature in the [feature dictionary](../docs/features.md).

## Distribution: why the raw data is withheld

The raw dataset is subscriber data - email-derived behavioral histories of real people - and is not distributed, in any form, at any granularity finer than the aggregates above. That is a subscriber-privacy commitment first, and it is also this project's open-source posture: consistent with the Open Source AI Definition, we publish **data information** - this datasheet's composition, collection, and preprocessing description, plus the complete feature-build and training SQL - sufficient for a skilled person to construct an equivalent dataset from their own list, rather than releasing the data itself. What is published is quarantined under `data/` (see the [data README](README.md)) and licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## Maintenance

Maintained by the StyleBlueprint SOOP maintainers under the maintenance loop in [CONTRIBUTING.md](../CONTRIBUTING.md): routine retrains change nothing here; a feature-set or methodology change regenerates this datasheet as part of the consistency set. If a published cell is ever found to expose what it should not, the remediation path is described in [SECURITY.md](../SECURITY.md) and the [data README](README.md).
