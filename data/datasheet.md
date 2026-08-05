# Datasheet: SOOP Reference-Fit Training Data

This document follows the shape of Gebru et al., ["Datasheets for Datasets"](https://arxiv.org/abs/1803.09010) (2021). It describes the training data behind the published [reference fit](reference-fit.json) and [model card](model-card.md) - statistically, not row by row. The raw data is not distributed; this datasheet is the **data information** that stands in for it (see "Distribution" below). All figures derive from the maintainers' banked export harness (the reference-fit export, generated 2026-08-05, aggregates banked behind a k-anonymity floor of 1,000).

## Motivation

The dataset exists to train one model for one purpose: ranking subscribers by their likelihood of unsubscribing within 30 days, so the [auto-rest playbook](../docs/playbook.md) can rest the riskiest slice of the list before they leave. It was created by the StyleBlueprint maintainers from the production email audience, for production use; the reference fit trained on it is published so adopters can verify their own implementation of the [methodology](../docs/methodology.md).

## Composition

- **Instances:** feature snapshots of email subscribers. Each row is one subscriber as of one monthly snapshot date - the 23 features of the [feature dictionary](../docs/features.md), computed over windows counting backward from that date, plus the label.
- **Scale:** **814,499 training rows** - roughly ~800K training rows (4 monthly snapshots of a ~200K-contact list). A further **163,866 rows** form the held-out evaluation split (contact-level deterministic hash, ~20% of contacts, all of a subscriber's snapshots on one side).
- **Label:** `unsubscribed_in_30d` - did this subscriber unsubscribe within 30 days of the snapshot date?
- **Class balance:** **12,628 positive rows**, a positive rate of **1.55%**. Unsubscribing is rare; this imbalance is why the model trains with automatic class weighting (and why its raw probabilities are inflated - see the [model card](model-card.md)).
- **Multiple rows per subscriber, by design:** a subscriber active across the window appears once per snapshot, giving the model examples of the same person at different fatigue and engagement states.

### Date range

The training window is 4 monthly snapshots, each pairing a 90-day feature lookback with a 30-day label window - together spanning roughly the 120 days preceding the export date of 2026-08-05.

### Categorical composition (k-bucketed)

> **Reading the counts:** each cell publishes both **training rows** (`n_rows` - contact-snapshots, up to 4 per subscriber) and **distinct contacts** (`n_contacts`). The k-anonymity floor's enforcement unit is distinct contacts: the training SQL keeps a categorical level only when at least 1,000 distinct subscribers carry it, and levels below that floor are bucketed into `other` before anything is trained or exported. Row counts can clear 1,000 while contact counts would not - the floor is asserted on contacts.

The four categorical features, as distributed across the 814,499 training rows. **The k-floor is already applied**: any level covering fewer than 1,000 distinct contacts in the training window was bucketed into `other` before training, so every cell below describes a group of at least 1,000 people. Level names are our production taxonomy - your own list will have its own.

#### `acquisition_source`

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `retention_com` | 412,622 | 112,939 | 50.7% |
| `activecampaign` | 401,877 | 103,027 | 49.3% |

#### `email_domain_category`

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `gmail` | 265,700 | 72,183 | 32.6% |
| `yahoo` | 182,949 | 48,029 | 22.5% |
| `other` | 165,331 | 43,075 | 20.3% |
| `outlook` | 72,049 | 18,739 | 8.8% |
| `aol` | 64,569 | 17,036 | 7.9% |
| `isp` | 52,969 | 13,905 | 6.5% |
| `apple` | 10,932 | 2,999 | 1.3% |

#### `dma`

The market/region distribution reads exactly like the regional-publisher story in the [feature dictionary](../docs/features.md): the covered Southern markets dominate the named levels, and the long tail of small markets lands in `other`.

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `other` | 268,426 | 71,592 | 33.0% |
| `unknown` | 123,267 | 31,808 | 15.1% |
| `Nashville-Davidson--Murfreesboro--Franklin TN` | 89,004 | 23,131 | 10.9% |
| `Memphis TN-MS-AR` | 54,998 | 14,255 | 6.8% |
| `Birmingham-Hoover AL` | 39,119 | 9,910 | 4.8% |
| `Louisville/Jefferson County KY-IN` | 31,577 | 8,162 | 3.9% |
| `No DMA` | 21,686 | 5,814 | 2.7% |
| `Atlanta-Sandy Springs-Roswell GA` | 15,061 | 4,302 | 1.8% |
| `Atlanta-Sandy Springs-Alpharetta GA` | 14,926 | 4,354 | 1.8% |
| `Data Center` | 14,898 | 4,412 | 1.8% |
| `Dallas-Fort Worth-Arlington TX` | 14,393 | 3,864 | 1.8% |
| `Birmingham AL` | 13,907 | 3,765 | 1.7% |
| `Chicago-Naperville-Elgin IL-IN` | 12,093 | 3,244 | 1.5% |
| `Charlotte-Concord-Gastonia NC-SC` | 10,339 | 2,753 | 1.3% |
| `New York-Newark-Jersey City NY-NJ` | 10,012 | 2,805 | 1.2% |
| `Washington-Arlington-Alexandria DC-VA-MD-WV` | 9,192 | 2,544 | 1.1% |
| `Los Angeles-Long Beach-Anaheim CA` | 7,447 | 2,033 | 0.9% |
| `New York-Newark-Jersey City NY-NJ-PA` | 6,305 | 1,601 | 0.8% |
| `Houston-Pasadena-The Woodlands TX` | 6,253 | 1,671 | 0.8% |
| `Philadelphia-Camden-Wilmington PA-NJ-DE-MD` | 5,908 | 1,584 | 0.7% |
| `St. Louis MO-IL` | 5,213 | 1,403 | 0.6% |
| `Miami-Fort Lauderdale-West Palm Beach FL` | 5,142 | 1,388 | 0.6% |
| `Knoxville TN` | 5,027 | 1,348 | 0.6% |
| `Chicago-Naperville-Elgin IL-IN-WI` | 4,881 | 1,240 | 0.6% |
| `Detroit-Warren-Dearborn MI` | 4,623 | 1,235 | 0.6% |
| `Tampa-St. Petersburg-Clearwater FL` | 4,563 | 1,221 | 0.6% |
| `International` | 4,356 | 1,320 | 0.5% |
| `Boston-Cambridge-Newton MA-NH` | 4,225 | 1,147 | 0.5% |
| `Jackson MS` | 3,881 | 1,043 | 0.5% |
| `Orlando-Kissimmee-Sanford FL` | 3,777 | 1,017 | 0.5% |

Two housekeeping notes on this table: some markets appear under two vintages of their official name (for example the two Atlanta and two New York levels) because the upstream geography reference changed naming conventions across the window, and `Data Center` marks addresses whose activity geolocates to hosting infrastructure rather than a residence.

#### `inbox_placement_state`

| Level | Training rows | Distinct contacts | Share of rows |
|-------|---------------|-------------------|---------------|
| `no_event` | 528,656 | 171,540 | 64.9% |
| `Inbox` | 130,055 | 57,708 | 16.0% |
| `Unknown` | 82,193 | 40,740 | 10.1% |
| `NA` | 65,276 | 43,620 | 8.0% |
| `Spam` | 8,319 | 5,254 | 1.0% |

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
