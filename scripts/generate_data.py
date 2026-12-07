"""
Generate realistic, deliberately messy pharmacy-benefit data for Summit
Health Plan, a fictional regional health insurer with commercial and
Medicare Advantage Part D members.

All data is synthetic: no real people, NDCs or NPIs.

Problems baked in on purpose, because they exist in real payer data:
  ELIGIBILITY (enrollment system)
    - one member, many coverage spans; admin changes split a span into
      contiguous pieces that must be merged ("gaps and islands")
    - open-ended spans sent as NULL *or* 9999-12-31
    - CDC replays (duplicate rows)
    - retroactive terminations: claims were already paid after the
      coverage end date the plan later recorded
  MEMBERS
    - DOB in two formats, gender as M / Male / F / female / U
  PHARMACY CLAIMS (PBM feed)
    - NDCs in four formats: 11-digit, 5-4-2 hyphenated, 10-digit
      hyphenated (4-4-2 / 5-3-2 / 5-4-1), and 11-digit with leading
      zeros stripped by a spreadsheet
    - NCPDP-style YYYYMMDD dates
    - reversals that arrive days or weeks after the original claim,
      sometimes followed by a re-bill
    - rejected claims (refill too soon, prior auth required, ...)
    - duplicate transmissions of the same claim
    - member ids with stray whitespace / lower case
    - some amounts formatted as "$1,234.50"
  FORMULARY
    - effective-dated: GLP-1s move to a higher tier with prior auth on
      commercial plans from 2025-07-01, which changes copays and drives
      a spike in PA rejections

Usage:
    python scripts/generate_data.py --out data/raw
"""
import argparse
import csv
import random
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

from faker import Faker

SEED = 7
START = date(2024, 1, 1)
END = date(2026, 11, 30)
OPEN_END = date(9999, 12, 31)
N_MEMBERS = 4000
GLP1_PA_DATE = date(2025, 7, 1)

PLANS = {
    "COMM-PPO": "commercial",
    "COMM-HDHP": "commercial",
    "MAPD-01": "medicare",
}

# generic_name, strength, therapeutic_class, is_brand, is_specialty, is_maintenance, cost per 30 days ($)
DRUGS = [
    ("atorvastatin", "20 MG TAB", "statin", False, False, True, 6),
    ("rosuvastatin", "10 MG TAB", "statin", False, False, True, 9),
    ("simvastatin", "40 MG TAB", "statin", False, False, True, 5),
    ("lisinopril", "10 MG TAB", "ras_antagonist", False, False, True, 4),
    ("losartan", "50 MG TAB", "ras_antagonist", False, False, True, 8),
    ("valsartan", "80 MG TAB", "ras_antagonist", False, False, True, 14),
    ("metformin", "500 MG TAB", "diabetes_oral", False, False, True, 5),
    ("glipizide", "5 MG TAB", "diabetes_oral", False, False, True, 6),
    ("semaglutide", "1 MG/DOSE PEN", "glp1_agonist", True, False, True, 935),
    ("tirzepatide", "5 MG/0.5ML PEN", "glp1_agonist", True, False, True, 1060),
    ("dulaglutide", "1.5 MG/0.5ML PEN", "glp1_agonist", True, False, True, 950),
    ("insulin glargine", "100 UNIT/ML PEN", "insulin", True, False, True, 290),
    ("sertraline", "50 MG TAB", "ssri", False, False, True, 7),
    ("escitalopram", "10 MG TAB", "ssri", False, False, True, 8),
    ("levothyroxine", "50 MCG TAB", "thyroid", False, False, True, 10),
    ("adalimumab", "40 MG/0.4ML PEN", "immunology", True, True, True, 6900),
    ("albuterol", "90 MCG INHALER", "respiratory", True, False, False, 55),
    ("amoxicillin", "500 MG CAP", "antibiotic", False, False, False, 9),
    ("azithromycin", "250 MG TAB", "antibiotic", False, False, False, 12),
    ("ibuprofen", "800 MG TAB", "nsaid", False, False, False, 6),
]
ACUTE = [d for d in DRUGS if not d[5]]

REJECT_CODES = {"79": "Refill too soon", "75": "Prior authorization required",
                "70": "Product/service not covered", "76": "Plan limitations exceeded"}


def iso(d: date) -> str:
    return d.isoformat()


def ncpdp(d: date) -> str:
    return d.strftime("%Y%m%d")


def rand_date(a: date, b: date) -> date:
    return a + timedelta(days=random.randint(0, max((b - a).days, 0)))


def money(x: float) -> str:
    if random.random() < 0.02:
        return f"${x:,.2f}"
    return f"{x:.2f}"


def make_ndcs():
    """Each drug gets 1-2 package NDCs. Returns ndc11 plus its native 10-digit layout."""
    out = []
    used = set()
    for i, d in enumerate(DRUGS):
        for _ in range(random.choice([1, 2])):
            layout = random.choice(["4-4-2", "5-3-2", "5-4-1"])
            while True:
                if layout == "4-4-2":
                    seg = (f"{random.randint(1000, 9999)}", f"{random.randint(0, 9999):04d}", f"{random.randint(0, 99):02d}")
                    ndc11 = "0" + seg[0] + seg[1] + seg[2]
                elif layout == "5-3-2":
                    seg = (f"{random.randint(10000, 99999)}", f"{random.randint(0, 999):03d}", f"{random.randint(0, 99):02d}")
                    ndc11 = seg[0] + "0" + seg[1] + seg[2]
                else:
                    seg = (f"{random.randint(10000, 99999)}", f"{random.randint(0, 9999):04d}", f"{random.randint(0, 9)}")
                    ndc11 = seg[0] + seg[1] + "0" + seg[2]
                # force a leading-zero labeler sometimes so the "Excel" format bites
                if random.random() < 0.3:
                    ndc11 = "00" + ndc11[2:]
                    if layout == "4-4-2":
                        seg = (ndc11[1:5], seg[1], seg[2])
                    else:
                        seg = (ndc11[:5], seg[1], seg[2])
                if ndc11 not in used:
                    used.add(ndc11)
                    break
            out.append({"drug_idx": i, "ndc11": ndc11, "native10": "-".join(seg)})
    return out


def messy_ndc(n: dict) -> str:
    r = random.random()
    if r < 0.55:
        return n["ndc11"]
    if r < 0.75:
        x = n["ndc11"]
        return f"{x[:5]}-{x[5:9]}-{x[9:]}"
    if r < 0.90:
        return n["native10"]
    return n["ndc11"].lstrip("0")  # spreadsheet ate the leading zeros


def main(out: Path):
    random.seed(SEED)
    fake = Faker("en_US")
    Faker.seed(SEED)
    loaded_at = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")

    # ---------------- reference: drugs / NDCs ----------------
    ndcs = make_ndcs()
    ndcs_by_drug = {}
    for n in ndcs:
        ndcs_by_drug.setdefault(n["drug_idx"], []).append(n)
    drug_ref = []
    for n in ndcs:
        g, strength, cls, brand, spec, maint, cost = DRUGS[n["drug_idx"]]
        drug_ref.append({
            "ndc11": n["ndc11"],
            "generic_name": g.upper(),
            "strength": strength,
            "therapeutic_class": cls,
            "brand_generic_code": "B" if brand else "G",
            "specialty_flag": "Y" if spec else "N",
            "maintenance_flag": "Y" if maint else "N",
            "_loaded_at": loaded_at,
        })

    # ---------------- formulary (effective dated) ----------------
    def base_tier(d):
        _, _, cls, brand, spec, _, _ = d
        if spec:
            return 5
        if not brand:
            return 1 if d[5] else 2
        return 3

    formulary = []
    for plan, lob in PLANS.items():
        for n in ndcs:
            d = DRUGS[n["drug_idx"]]
            t = base_tier(d)
            pa = "Y" if d[4] else "N"
            if d[2] == "glp1_agonist" and lob == "commercial":
                formulary.append({"plan_id": plan, "ndc11": n["ndc11"], "tier": t, "prior_auth_required": pa,
                                  "effective_from": iso(date(2023, 1, 1)), "effective_to": iso(GLP1_PA_DATE - timedelta(days=1)),
                                  "_loaded_at": loaded_at})
                formulary.append({"plan_id": plan, "ndc11": n["ndc11"], "tier": 4, "prior_auth_required": "Y",
                                  "effective_from": iso(GLP1_PA_DATE), "effective_to": "",
                                  "_loaded_at": loaded_at})
            else:
                formulary.append({"plan_id": plan, "ndc11": n["ndc11"], "tier": t, "prior_auth_required": pa,
                                  "effective_from": iso(date(2023, 1, 1)), "effective_to": "",
                                  "_loaded_at": loaded_at})

    def tier_for(plan, ndc11, d, glp1):
        if glp1 and PLANS[plan] == "commercial" and d >= GLP1_PA_DATE:
            return 4
        return base_tier(DRUGS[next(n["drug_idx"] for n in ndcs if n["ndc11"] == ndc11)])

    # ---------------- pharmacies ----------------
    chains = ["CornerCare Pharmacy", "ValleyMed Drug", "QuickRx", "Hometown Apothecary", "Pinewood Pharmacy"]
    pharmacies = []
    npis = set()

    def new_npi():
        while True:
            x = str(random.randint(1_000_000_000, 1_999_999_999))
            if x not in npis:
                npis.add(x)
                return x

    for i in range(55):
        chain = random.choice(chains)
        pharmacies.append({"npi": new_npi(), "pharmacy_name": f"{chain} #{random.randint(100, 999)}",
                           "pharmacy_type": "retail", "chain_name": chain if chain != "Hometown Apothecary" else "",
                           "state": random.choice(["CO", "CO", "CO", "UT", "WY", "NM"]), "_loaded_at": loaded_at})
    mail = {"npi": new_npi(), "pharmacy_name": "Summit Home Delivery", "pharmacy_type": "mail_order",
            "chain_name": "", "state": "CO", "_loaded_at": loaded_at}
    specialty = {"npi": new_npi(), "pharmacy_name": "Summit Specialty Pharmacy", "pharmacy_type": "specialty",
                 "chain_name": "", "state": "CO", "_loaded_at": loaded_at}
    pharmacies += [mail, specialty]
    retail = [p for p in pharmacies if p["pharmacy_type"] == "retail"]

    # ---------------- members & eligibility ----------------
    members, eligibility = [], []
    member_spans = {}  # member_id -> list of (plan, start, end)  -- the TRUE coverage
    for i in range(1, N_MEMBERS + 1):
        mid = f"SH{i:07d}"
        medicare = random.random() < 0.35
        age_2024 = random.randint(65, 92) if medicare else random.randint(18, 64)
        dob = date(2024 - age_2024, random.randint(1, 12), random.randint(1, 28))
        sex = random.choice(["F", "M"])
        members.append({
            "member_id": mid,
            "first_name": fake.first_name_female() if sex == "F" else fake.first_name_male(),
            "last_name": fake.last_name(),
            "date_of_birth": dob.isoformat() if random.random() < 0.8 else dob.strftime("%m/%d/%Y"),
            "gender": random.choice({"F": ["F", "F", "Female", "f"], "M": ["M", "M", "Male", "m"]}[sex]) if random.random() > 0.01 else "U",
            "zip_code": random.choice(["80202", "80301", "80525", "80903", "81501", "84101", "82001", "87501"]),
            "_loaded_at": loaded_at,
        })

        plan = "MAPD-01" if medicare else random.choice(["COMM-PPO", "COMM-PPO", "COMM-HDHP"])
        spans = []
        s = date(2022, random.randint(1, 12), 1) if random.random() < 0.7 else rand_date(START, date(2026, 6, 1)).replace(day=1)
        while s <= END:
            # plan switch at Jan 1 for some commercial members
            if random.random() < 0.15 and PLANS[plan] == "commercial":
                e = date(random.randint(max(s.year, 2024), 2026), 12, 31)
                if e < s:
                    e = OPEN_END
            elif random.random() < 0.18:
                term = rand_date(s + timedelta(days=60), END + timedelta(days=200))
                e = (term.replace(day=28) + timedelta(days=4)).replace(day=1) - timedelta(days=1)  # month end
            else:
                e = OPEN_END
            spans.append((plan, s, e))
            if e >= END:
                break
            if e.month == 12 and e.day == 31 and random.random() < 0.85:
                plan = "COMM-HDHP" if plan == "COMM-PPO" else ("COMM-PPO" if plan == "COMM-HDHP" else plan)
                s = e + timedelta(days=1)
            elif random.random() < 0.35:
                s = (e + timedelta(days=random.randint(31, 200))).replace(day=1)  # re-enrolls after a gap
            else:
                break
        member_spans[mid] = spans

        # write spans the way the enrollment system sends them
        for plan_id, s0, e0 in spans:
            pieces = [(s0, e0)]
            if random.random() < 0.12 and (min(e0, END) - s0).days > 90:  # admin change splits span
                cut = rand_date(s0 + timedelta(days=30), min(e0, END) - timedelta(days=30))
                pieces = [(s0, cut), (cut + timedelta(days=1), e0)]
            for ps, pe in pieces:
                end_val = iso(pe) if pe != OPEN_END else random.choice(["", "9999-12-31"])
                row = {"member_id": mid, "plan_id": plan_id, "coverage_start_date": iso(ps),
                       "coverage_end_date": end_val, "record_updated_at": iso(ps) + " 06:00:00",
                       "_loaded_at": loaded_at}
                eligibility.append(row)
                if random.random() < 0.03:
                    eligibility.append(dict(row))  # CDC replay

    # ---------------- claims ----------------
    claims = []
    seq = [100000000]

    def cid():
        seq[0] += 1
        return f"C{seq[0]}"

    def plan_on(mid, d, allow_retro=False):
        for plan_id, s, e in member_spans[mid]:
            if s <= d <= e:
                return plan_id
            if allow_retro and e < d <= e + timedelta(days=30):
                return plan_id
        return None

    def add_claim(mid, plan_id, ndc, d, days, pharm, status, reject=None, adj_delay=0):
        drug = DRUGS[ndc["drug_idx"]]
        glp1 = drug[2] == "glp1_agonist"
        tier = tier_for(plan_id, ndc["ndc11"], d, glp1)
        ingredient = round(drug[6] * days / 30 * random.uniform(0.95, 1.05), 2)
        fee = 0.0 if pharm["pharmacy_type"] != "retail" else round(random.uniform(1.5, 2.5), 2)
        mult = 1.5 if plan_id == "COMM-HDHP" else 1.0
        copay = {1: 5, 2: 15, 3: 45, 4: 90}.get(tier)
        total = ingredient + fee
        if copay is None:
            member_paid = min(total * 0.25, 250)
        else:
            member_paid = copay * mult * (2 if days >= 90 else 1)
        member_paid = round(min(member_paid, total), 2)
        plan_paid = round(total - member_paid, 2)
        if status == "X":
            ingredient = fee = member_paid = plan_paid = 0.0
        member_id_raw = mid if random.random() > 0.04 else random.choice([mid.lower(), f" {mid}", f"{mid}  "])
        row = {
            "claim_id": cid(), "reversal_of_claim_id": "",
            "member_id": member_id_raw, "plan_id": plan_id, "ndc": messy_ndc(ndc),
            "pharmacy_npi": pharm["npi"], "fill_date": ncpdp(d), "days_supply": days,
            "quantity": days * (1 if drug[3] is False else random.choice([1, 1, 0.1])),
            "claim_status": {"P": random.choice(["P", "P", "P", "Paid"]),
                             "X": random.choice(["X", "X", "Rejected"])}[status],
            "reject_code": reject or "",
            "ingredient_cost": money(ingredient), "dispensing_fee": money(fee),
            "member_paid": money(member_paid), "plan_paid": money(plan_paid),
            "adjudicated_at": (datetime.combine(d, datetime.min.time()) + timedelta(days=adj_delay, hours=random.randint(8, 20))).strftime("%Y-%m-%d %H:%M:%S"),
            "_loaded_at": loaded_at,
        }
        claims.append(row)
        return row

    def reverse(orig, rebill_ndc=None, mid=None, d=None, days=None, pharm=None):
        delay = random.randint(1, 25)
        adj = datetime.strptime(orig["adjudicated_at"], "%Y-%m-%d %H:%M:%S") + timedelta(days=delay)
        rev = dict(orig)
        rev.update({
            "claim_id": cid(), "reversal_of_claim_id": orig["claim_id"],
            "claim_status": random.choice(["R", "R", "Reversed"]), "reject_code": "",
            "adjudicated_at": adj.strftime("%Y-%m-%d %H:%M:%S"),
        })
        for k in ["ingredient_cost", "dispensing_fee", "member_paid", "plan_paid"]:
            v = float(orig[k].replace("$", "").replace(",", ""))
            rev[k] = f"{-v:.2f}"
        claims.append(rev)

    for m in members:
        mid = m["member_id"]
        age = 2024 - int(m["date_of_birth"][-4:] if "/" in m["date_of_birth"] else m["date_of_birth"][:4])
        old = age >= 65
        home = random.choice(retail)
        uses_mail = random.random() < (0.35 if old else 0.15)
        has_retro = any(e < END for _, _, e in member_spans[mid]) and random.random() < 0.25
        cov_start = member_spans[mid][0][1]
        cov_end = max(e for _, _, e in member_spans[mid])

        regimens = []
        p = (lambda base, senior: senior if old else base)
        if random.random() < p(0.18, 0.45): regimens.append(random.choice([0, 1, 2]))
        if random.random() < p(0.18, 0.48): regimens.append(random.choice([3, 4, 5]))
        diabetic = random.random() < p(0.10, 0.25)
        if diabetic:
            regimens.append(random.choice([6, 7]))
            if random.random() < 0.15: regimens.append(11)
        if random.random() < p(0.11, 0.07): regimens.append(random.choice([12, 13]))
        if random.random() < 0.08: regimens.append(14)
        if random.random() < 0.008: regimens.append(15)
        glp1_start = None
        if (diabetic and random.random() < 0.45) or (not old and random.random() < 0.05):
            regimens.append(random.choice([8, 8, 9, 10]))
            # uptake accelerates over time
            glp1_start = START + timedelta(days=int((END - START).days * (random.random() ** 0.5)))

        for di in regimens:
            drug = DRUGS[di]
            ndc = random.choice(ndcs_by_drug[di])
            is_glp1 = drug[2] == "glp1_agonist"
            adherent = random.random() < (0.72 if not is_glp1 else 0.6)
            start_bound = max(cov_start, START - timedelta(days=60))
            d = glp1_start if is_glp1 else rand_date(start_bound, start_bound + timedelta(days=120))
            first_fill = True
            while d <= END:
                plan_id = plan_on(mid, d, allow_retro=has_retro)
                if plan_id is None:
                    d += timedelta(days=30)
                    if d > cov_end:
                        break
                    continue
                pharm = specialty if drug[4] else (mail if uses_mail else home)
                days = 90 if pharm is mail else 30
                if d >= START:
                    # new GLP-1 start on a commercial plan after the formulary change hits PA
                    if is_glp1 and first_fill and PLANS[plan_id] == "commercial" and d >= GLP1_PA_DATE:
                        add_claim(mid, plan_id, ndc, d, days, pharm, "X", "75")
                        if random.random() < 0.3:
                            break  # PA denied / patient abandons
                        d += timedelta(days=random.randint(5, 14))
                    elif random.random() < 0.025:
                        add_claim(mid, plan_id, ndc, d - timedelta(days=4), days, pharm, "X", "79")
                    orig = add_claim(mid, plan_id, ndc, d, days, pharm, "P")
                    if random.random() < 0.03:
                        reverse(orig)
                        if random.random() < 0.5:  # re-billed correctly a day later
                            add_claim(mid, plan_id, ndc, d, days, pharm, "P", adj_delay=1)
                    if random.random() < 0.01:
                        claims.append(dict(orig))  # duplicate transmission
                first_fill = False
                gap = random.randint(-3, 5) if adherent else random.randint(5, 45)
                d += timedelta(days=days + gap)
                if random.random() < (0.015 if adherent else 0.04):
                    break  # discontinued

        # acute fills
        for _ in range(random.choice([0, 0, 1, 1, 2, 3, 4])):
            d = rand_date(START, END)
            plan_id = plan_on(mid, d)
            if not plan_id:
                continue
            drug_i = DRUGS.index(random.choice(ACUTE))
            ndc = random.choice(ndcs_by_drug[drug_i])
            if random.random() < 0.02:
                add_claim(mid, plan_id, ndc, d, 10, home, "X", "70")
                continue
            add_claim(mid, plan_id, ndc, d, random.choice([5, 7, 10]), home, "P")

    random.shuffle(claims)
    random.shuffle(eligibility)

    print(f"Writing raw data to {out}/")
    for name, rows in [("members", members), ("eligibility", eligibility), ("pharmacy_claims", claims),
                       ("pharmacies", pharmacies), ("formulary", formulary), ("ndc_reference", drug_ref)]:
        out.mkdir(parents=True, exist_ok=True)
        with (out / f"{name}.csv").open("w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
            w.writeheader()
            w.writerows(rows)
        print(f"  {name:<18} {len(rows):>8,} rows")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--out", default="data/raw", type=Path)
    main(p.parse_args().out)
