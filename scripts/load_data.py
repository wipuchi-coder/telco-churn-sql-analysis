"""Load the IBM-style Telco CSV or a reproducible synthetic snapshot with COPY."""

import argparse
import csv
import os
import re
from decimal import Decimal, InvalidOperation
from pathlib import Path
from random import Random

import psycopg
from psycopg import sql

RAW = Path(__file__).resolve().parents[1] / "data" / "raw"
ADDONS = (
    ("online_security", "OnlineSecurity"), ("online_backup", "OnlineBackup"),
    ("device_protection", "DeviceProtection"), ("tech_support", "TechSupport"),
    ("streaming_tv", "StreamingTV"), ("streaming_movies", "StreamingMovies"),
)
FIELDS = {
    "customers": (
        ("customer_id", "customerID"), ("gender", "gender"), ("senior_citizen", "SeniorCitizen"),
        ("partner", "Partner"), ("dependents", "Dependents"),
    ),
    "contracts": (
        ("customer_id", "customerID"), ("tenure_months", "tenure"), ("contract_type", "Contract"),
        ("paperless_billing", "PaperlessBilling"), ("payment_method", "PaymentMethod"),
        ("monthly_charges", "MonthlyCharges"), ("total_charges_raw", "TotalCharges"), ("churn", "Churn"),
    ),
    "customer_services": (
        ("customer_id", "customerID"), ("phone_service", "PhoneService"),
        ("multiple_lines", "MultipleLines"), ("internet_service", "InternetService"), *ADDONS,
    ),
}
CONTRACTS = ("Month-to-month", "One year", "Two year")
PAYMENTS = ("Electronic check", "Mailed check", "Bank transfer (automatic)", "Credit card (automatic)")
MONEY_TEXT = re.compile(r"[0-9]+(?:[.][0-9]+)?")


def money(cents):
    return Decimal(cents).scaleb(-2)


def yes_no(active):
    return "Yes" if active else "No"


def mock(seed):
    rng = Random(seed)
    rows = {table: [] for table in FIELDS}
    for number in range(80_000):
        customer = f"T{number:06d}"
        senior = rng.random() < 0.16
        partner = rng.random() < (0.54 if senior else 0.48)
        dependents = rng.random() < (0.12 if senior else 0.40 if partner else 0.22)
        rows["customers"].append((customer, rng.choice(("Male", "Female")), int(senior), partner, dependents))

        contract = rng.choices(CONTRACTS, (56, 22, 22))[0]
        if number < 400:
            tenure = 0
        elif contract == CONTRACTS[0]:
            tenure = 1 + int(72 * rng.random() ** 1.85)
        else:
            tenure = 1 + int(72 * rng.random() ** 0.57)
        payment_weights = (48, 21, 16, 15) if contract == CONTRACTS[0] else (17, 25, 29, 29)
        payment = rng.choices(PAYMENTS, payment_weights)[0]
        paperless = rng.random() < (0.76 if payment == PAYMENTS[0] else 0.54)

        internet = rng.choices(("DSL", "Fiber optic", "No"), (34, 44, 22))[0]
        phone = internet != "DSL" or rng.random() < 0.72
        multiple = phone and rng.random() < (0.57 if internet == "Fiber optic" else 0.36)
        enabled = [internet != "No" and rng.random() < min(0.85, base + tenure * 0.004)
                   for base in (0.20, 0.23, 0.23, 0.17, 0.37, 0.36)]
        service_labels = [yes_no(value) if internet != "No" else "No internet service" for value in enabled]
        rows["customer_services"].append((customer, yes_no(phone), yes_no(multiple) if phone else "No phone service",
                                         internet, *service_labels))

        internet_cents = {"No": 0, "DSL": 2600, "Fiber optic": 4800}[internet]
        cents = 1750 + 600 * phone + 800 * multiple + internet_cents + 520 * sum(enabled)
        cents += rng.randint(-340, 410) - (400 if contract == "Two year" else 0)
        monthly = money(cents)
        lifetime = " " if tenure == 0 else str(money(cents * tenure + rng.randint(-250, 350) * tenure))
        risk = (0.124 + 0.166 * (contract == CONTRACTS[0]) - 0.061 * (contract == CONTRACTS[2])
                + 0.104 * (internet == "Fiber optic") + 0.087 * (payment == PAYMENTS[0])
                + 0.082 * (tenure <= 6) - 0.048 * enabled[3] - 0.037 * enabled[0]
                - 0.046 * (tenure >= 49) + 0.028 * senior)
        churn = tenure > 0 and rng.random() < risk
        rows["contracts"].append((customer, tenure, contract, paperless, payment, monthly, lifetime, churn))
    return rows


def parse_csv(path):
    rows = {table: [] for table in FIELDS}
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source, strict=True)
        required = {header for columns in FIELDS.values() for _, header in columns}
        missing = required - set(reader.fieldnames or ())
        if missing:
            raise ValueError(f"Missing columns: {', '.join(sorted(missing))}")
        for row in reader:
            if None in row or any(row[key] is None for key in required):
                raise ValueError(f"Malformed CSV row {reader.line_num}")
            for field in ("Partner", "Dependents", "PaperlessBilling", "Churn"):
                val = row[field].strip()
                if val not in {"Yes", "No"}:
                    raise ValueError(f"Expected Yes/No in {field} on CSV row {reader.line_num}")
                row[field] = val == "Yes"
            raw_total = row["TotalCharges"].strip()
            if raw_total and (not MONEY_TEXT.fullmatch(raw_total)
                              or Decimal(raw_total) >= Decimal("99999999.995")):
                raise ValueError(f"Invalid TotalCharges on CSV row {reader.line_num}")
            for table, fields in FIELDS.items():
                rows[table].append(tuple(
                    row[header] if header == "TotalCharges" or isinstance(row[header], bool) else row[header].strip()
                    for _, header in fields
                ))
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--mock", action="store_true", help="Generate the default synthetic data")
    mode.add_argument("--csv", nargs="?", const=RAW, type=Path, help="Load a CSV path or the only CSV in data/raw")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    dsn = os.getenv("DATABASE_URL") or psycopg.conninfo.make_conninfo(
        host="127.0.0.1", port=os.getenv("POSTGRES_PORT", "5434"), user="telco",
        dbname="telco", password=os.getenv("POSTGRES_PASSWORD", "telco_local"), connect_timeout=5,
    )
    try:
        source = args.csv
        if source is not None and source.is_dir():
            files = [p for p in source.iterdir() if p.is_file() and p.suffix.lower() == ".csv"]
            if len(files) != 1:
                parser.error(f"Expected exactly one CSV in {source}; pass an explicit path.")
            source = files[0]
        rows = mock(args.seed) if source is None else parse_csv(source)
        counts = {}
        with psycopg.connect(dsn) as connection, connection.cursor() as cursor:
            for table, fields in FIELDS.items():
                statement = sql.SQL("COPY {} ({}) FROM STDIN").format(
                    sql.Identifier("public", table),
                    sql.SQL(", ").join(sql.Identifier(column) for column, _ in fields),
                )
                with cursor.copy(statement) as copy:
                    for row in rows[table]:
                        copy.write_row(row)
                counts[table] = cursor.rowcount
    except (psycopg.Error, OSError, ValueError, csv.Error, InvalidOperation) as exc:
        parser.exit(1, f"Load failed: {exc}\n")
    for table, count in counts.items():
        print(f"{table}: {count:,}")


if __name__ == "__main__":
    main()
