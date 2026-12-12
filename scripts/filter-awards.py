"""Cut a USAspending prime-transactions CSV to the slice Vindor keeps,
streaming.

A month of transactions is ~1.8 GB of CSV, too big to keep, so this keeps
the larger awards (and smaller ones in IT) and only the columns
scripts/build-graph.py reads. The award's size decides whether a row is
kept and is then dropped: no dollar column is written. Standard library
only.

    python3 -I scripts/filter-awards.py IN.csv OUT.csv
"""

import csv
import sys

# The cut, on the award's current or potential size. Read here and nowhere
# else; the values never leave this script.
IT_THRESHOLD = 25_000.0
THRESHOLD = 250_000.0

COLUMNS = """contract_transaction_unique_key contract_award_unique_key
award_id_piid parent_award_id_piid modification_number action_date
period_of_performance_start_date
period_of_performance_current_end_date period_of_performance_potential_end_date
awarding_agency_code awarding_agency_name awarding_sub_agency_code
awarding_sub_agency_name awarding_office_code awarding_office_name
recipient_uei recipient_name recipient_doing_business_as_name
recipient_parent_uei recipient_parent_name recipient_state_code naics_code
naics_description product_or_service_code product_or_service_code_description
prime_award_base_transaction_description transaction_description
solicitation_identifier type_of_set_aside_code type_of_set_aside
number_of_offers_received extent_competed_code
contracting_officers_determination_of_business_size award_type_code type_of_idc
usaspending_permalink""".split()


def amount(raw):
    try:
        return float(raw)
    except ValueError:
        return 0.0


def is_it(row):
    naics, psc = row["naics_code"], row["product_or_service_code"]
    return (
        naics.startswith("5415")
        or naics == "518210"
        or psc.startswith("D")
        or psc.startswith("7")
    )


def keep(row):
    value = max(
        amount(row["current_total_value_of_award"]),
        amount(row["potential_total_value_of_award"]),
    )
    return value >= (IT_THRESHOLD if is_it(row) else THRESHOLD)


def main(src, dst):
    csv.field_size_limit(sys.maxsize)
    kept = seen = 0
    with open(src, newline="", encoding="utf-8") as f, open(
        dst, "w", newline="", encoding="utf-8"
    ) as out:
        reader = csv.DictReader(f)
        writer = csv.DictWriter(out, COLUMNS, extrasaction="ignore")
        writer.writeheader()
        for row in reader:
            seen += 1
            if keep(row):
                writer.writerow(row)
                kept += 1
    print(f"{src}: kept {kept} of {seen} transactions", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
