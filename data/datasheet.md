# Datasheet: SOOP Reference-Fit Training Data

This document follows the shape of Gebru et al., ["Datasheets for Datasets"](https://arxiv.org/abs/1803.09010) (2021). It describes the training data behind the published [reference fit](reference-fit.json) and [model card](model-card.md) - statistically, not row by row. The raw data is not distributed; this datasheet is the **data information** that stands in for it (see "Distribution" below). All figures derive from the maintainers' banked export harness (the reference-fit export, generated 2026-07-27, aggregates banked behind a k-anonymity floor of 1,000).

## Motivation

The dataset exists to train one model for one purpose: ranking subscribers by their likelihood of unsubscribing within 30 days, so the [auto-rest playbook](../docs/playbook.md) can rest the riskiest slice of the list before they leave. It was created by the StyleBlueprint maintainers from the production email audience, for production use; the reference fit trained on it is published so adopters can verify their own implementation of the [methodology](../docs/methodology.md).

## Composition

- **Instances:** feature snapshots of email subscribers. Each row is one subscriber as of one monthly snapshot date - the 23 features of the [feature dictionary](../docs/features.md), computed over windows counting backward from that date, plus the label.
- **Scale:** **805,990 training rows** - roughly ~800K training rows (4 monthly snapshots of a ~200K-contact list). A further **162,139 rows** form the held-out evaluation split (contact-level deterministic hash, ~20% of contacts, all of a subscriber's snapshots on one side).
- **Label:** `unsubscribed_in_30d` - did this subscriber unsubscribe within 30 days of the snapshot date?
- **Class balance:** **11,597 positive rows**, a positive rate of **1.44%**. Unsubscribing is rare; this imbalance is why the model trains with automatic class weighting (and why its raw probabilities are inflated - see the [model card](model-card.md)).
- **Multiple rows per subscriber, by design:** a subscriber active across the window appears once per snapshot, giving the model examples of the same person at different fatigue and engagement states.

### Date range

The training window is 4 monthly snapshots, each pairing a 90-day feature lookback with a 30-day label window - together spanning roughly the 120 days preceding the export date of 2026-07-27.

### Categorical composition (k-bucketed)

> **Reading the counts:** each `n` in these tables is a count of training rows (contact-snapshots - up to 4 per subscriber, one per monthly snapshot), not distinct subscribers. The k-anonymity floor's enforcement unit is distinct subscribers: the training SQL keeps a categorical level only when at least 1,000 distinct subscribers carry it, and levels below that floor are bucketed into `other` before anything is trained or exported.

The four categorical features, as distributed across the 805,990 training rows. **The k-floor is already applied**: any level covering fewer than 1,000 distinct contacts in the training window was bucketed into `other` before training, so every cell below describes a group of at least 1,000 people. Level names are our production taxonomy - your own list will have its own.

#### `acquisition_source`

| Level | Training rows | Share |
|-------|---------------|-------|
| `retention_com` | 408,468 | 50.7% |
| `activecampaign` | 397,522 | 49.3% |

#### `email_domain_category`

| Level | Training rows | Share |
|-------|---------------|-------|
| `gmail` | 262,653 | 32.6% |
| `yahoo` | 182,679 | 22.7% |
| `other` | 160,568 | 19.9% |
| `outlook` | 71,988 | 8.9% |
| `aol` | 64,301 | 8.0% |
| `isp` | 52,967 | 6.6% |
| `apple` | 10,834 | 1.3% |

#### `dma`

The market/region distribution reads exactly like the regional-publisher story in the [feature dictionary](../docs/features.md): the covered Southern markets dominate the named levels, and the long tail of small markets lands in `other`.

| Level | Training rows | Share |
|-------|---------------|-------|
| `other` | 267,129 | 33.1% |
| `unknown` | 118,206 | 14.7% |
| `Nashville-Davidson--Murfreesboro--Franklin TN` | 88,855 | 11.0% |
| `Memphis TN-MS-AR` | 54,756 | 6.8% |
| `Birmingham-Hoover AL` | 39,206 | 4.9% |
| `Louisville/Jefferson County KY-IN` | 31,545 | 3.9% |
| `No DMA` | 21,573 | 2.7% |
| `Atlanta-Sandy Springs-Roswell GA` | 14,985 | 1.9% |
| `Atlanta-Sandy Springs-Alpharetta GA` | 14,978 | 1.9% |
| `Dallas-Fort Worth-Arlington TX` | 14,318 | 1.8% |
| `Data Center` | 14,257 | 1.8% |
| `Birmingham AL` | 13,814 | 1.7% |
| `Chicago-Naperville-Elgin IL-IN` | 12,057 | 1.5% |
| `Charlotte-Concord-Gastonia NC-SC` | 10,299 | 1.3% |
| `New York-Newark-Jersey City NY-NJ` | 9,905 | 1.2% |
| `Washington-Arlington-Alexandria DC-VA-MD-WV` | 9,071 | 1.1% |
| `Los Angeles-Long Beach-Anaheim CA` | 7,391 | 0.9% |
| `New York-Newark-Jersey City NY-NJ-PA` | 6,323 | 0.8% |
| `Houston-Pasadena-The Woodlands TX` | 6,245 | 0.8% |
| `Philadelphia-Camden-Wilmington PA-NJ-DE-MD` | 5,854 | 0.7% |
| `St. Louis MO-IL` | 5,170 | 0.6% |
| `Miami-Fort Lauderdale-West Palm Beach FL` | 5,134 | 0.6% |
| `Knoxville TN` | 5,012 | 0.6% |
| `Chicago-Naperville-Elgin IL-IN-WI` | 4,891 | 0.6% |
| `Detroit-Warren-Dearborn MI` | 4,601 | 0.6% |
| `Tampa-St. Petersburg-Clearwater FL` | 4,547 | 0.6% |
| `Boston-Cambridge-Newton MA-NH` | 4,196 | 0.5% |
| `International` | 4,041 | 0.5% |
| `Jackson MS` | 3,871 | 0.5% |
| `Orlando-Kissimmee-Sanford FL` | 3,760 | 0.5% |

Two housekeeping notes on this table: some markets appear under two vintages of their official name (for example the two Atlanta and two New York levels) because the upstream geography reference changed naming conventions across the window, and `Data Center` marks addresses whose activity geolocates to hosting infrastructure rather than a residence.

#### `inbox_placement_state`

| Level | Training rows | Share |
|-------|---------------|-------|
| `no_event` | 557,862 | 69.2% |
| `Inbox` | 111,731 | 13.9% |
| `Unknown` | 70,883 | 8.8% |
| `NA` | 56,917 | 7.1% |
| `Spam` | 8,597 | 1.1% |

Note the shape: most rows have no placement event at all (`no_event`), which is why "never measured" is modeled as its own explicit level rather than as missing data - see the [feature dictionary](../docs/features.md).

## Collection

All data is collected in the ordinary operation of the publishing business; nothing was gathered for model training that was not already gathered to send email.

- **First-party email engagement** - sends, opens, clicks, and subscription status changes recorded by the ESP for our own list.
- **First-party site analytics** - site visits joined to email identity, feeding the optional site-behavior tier and the RFV engagement score.
- **AudiencePoint** - the data partner's cross-platform engagement score and inbox-placement events, feeding the optional AudiencePoint tier.

## Preprocessing

- **Eligibility filter:** subscribers with fewer than 3 sends in the 90-day window are unscoreable and excluded from the ranked population (they carry score 0 / decile 0 - *unknown*, not *safe*). Terminal statuses (unsubscribed, bounced) are likewise not eligible feature rows; an unsubscribe inside a snapshot's label window is what makes that snapshot a positive example.
- **k-anonymity bucketing:** for the published artifacts, every categorical level with fewer than 1,000 distinct contacts in the training window was collapsed into `other` *before training*, so no published coefficient or distribution cell describes a group smaller than the floor.
- **Missing-data conventions:** rate features are NULL (missing), not zero, when the denominator is zero; a subscriber with no placement event carries the explicit `no_event` level and a fixed sentinel recency rather than NULL. Both conventions are defined per feature in the [feature dictionary](../docs/features.md).

## Distribution: why the raw data is withheld


The raw dataset is subscriber data - email-derived behavioral histories of real people - and is not distributed, in any form, at any granularity finer than the aggregates above. That is a subscriber-privacy commitment first, and it is also this project's open-source posture: consistent with the Open Source AI Definition, we publish **data information** - this datasheet's composition, collection, and preprocessing description, plus the complete feature-build and training SQL - sufficient for a skilled person to construct an equivalent dataset from their own list, rather than releasing the data itself. What is published is quarantined under `data/` (see the [data README](README.md)) and licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## Maintenance

Maintained by the StyleBlueprint SOOP maintainers under the maintenance loop in [CONTRIBUTING.md](../CONTRIBUTING.md): routine retrains change nothing here; a feature-set or methodology change regenerates this datasheet as part of the consistency set. If a published cell is ever found to expose what it should not, the remediation path is described in [SECURITY.md](../SECURITY.md) and the [data README](README.md).
