"""Fixed, public generation constants for the Phase B synthetic corpus."""

SCHEMA_VERSION = "ff-kestrel-00n.semantic-output.v1"
FAMILIES = tuple(f"B{i}" for i in range(1, 9))
SPLIT_SEEDS = {"train": 2026112801, "dev": 2026112802}
PAIR_COUNTS = {"train": 100, "dev": 20}

NAMES = {
    "train": {
        "first": "Ari Mara Tessa Lena Ivo Omar Nia Kellan Rhea Soren Mira Tala Ren Anika Bram Esme Juno Oren Petra Silas".split(),
        "middle": "Alden Beatrix Corin Delia Evren Fia Galen Hestia Ilan Jessa Kiran Luma Merek Nola Oriel Pella Quen Riven Sella Tovin".split(),
        "last": "Lorne Vale Mercer Rowan Bell Arden Frost Hale Keene Marlow Voss Rook Sable Wren Calder Finch Ellery Hart Lowell Morrow".split(),
    },
    "dev": {
        "first": "Nell Kira Rowan Ellis Della Felix Greta Hugo Imogen Jasper Kaia Lucan Maeve Nolan Opal Quinn Rafi Selene Theo Uma".split(),
        "middle": "Afton Blythe Cormac Daria Eamon Freya Greer Holden Imani Jory Kellan Liora Merrick Nessa Orin Paloma Quill Roslin Soren Talia".split(),
        "last": "Dawes Egan Fenwick Grey Hollis Irwin Jory Kade Lyle Niven Orso Pike Quill Rhys Sayer Thorne Upton Venn Wynn Yarrow".split(),
    },
    "qual": {
        "first": "Veda Suri Amias Briar Cato Dorian Elara Faye Gideon Hana Idris Jess Koa Livia Miro Noa Orla Pax Romy Stellan".split(),
        "middle": "Asha Belen Carys Devlin Eira Faron Giselle Hadrian Ione Jalen Kestrel Leora Maelin Niko Odette Perrin Runa Sable Taren Vanya".split(),
        "last": "Alderby Bracken Corwin Damaris Evern Fallow Gannet Huxley Isley Juniper Kestrel Larkin Merritt Norwood Oakes Perrin Questor Rill Solace Tolland".split(),
    },
}

OBJECTS = {
    "item": ("brass key", "paper parcel", "blue folder", "glass token", "linen map", "copper tag"),
    "container": ("cedar case", "woven pouch", "stone cabinet", "canvas box", "tin drawer", "leather satchel"),
    "place": ("archive", "workshop", "courtyard", "station", "pier", "garden"),
    "thing": ("signal tower", "beacon", "weather mast", "lamp", "relay", "marker"),
}

TEMPLATE_IDS = {
    "B1": {"train": ("B1.T1.nested-holding", "B1.T2.passive-nested"), "dev": ("B1.D1.relative-container", "B1.D2.location-clause"), "qual": ("B1.Q1.fronted-location", "B1.Q2.reduced-relative")},
    "B2": {"train": ("B2.T1.alias-pronoun", "B2.T2.role-nominal"), "dev": ("B2.D1.appositive-alias", "B2.D2.delayed-anaphor"), "qual": ("B2.Q1.discourse-alias", "B2.Q2.split-clause")},
    "B3": {"train": ("B3.T1.homonym-unresolved", "B3.T2.homonym-resolved"), "dev": ("B3.D1.role-collision", "B3.D2.late-reference"), "qual": ("B3.Q1.shared-name", "B3.Q2.underspecified-signer")},
    "B4": {"train": ("B4.T1.active-shields", "B4.T2.passive-shields"), "dev": ("B4.D1.active-protects", "B4.D2.passive-protects"), "qual": ("B4.Q1.credits-shielding", "B4.Q2.shelter-construction")},
    "B5": {"train": ("B5.T1.colleague-letter-handover", "B5.T2.passive-handover"), "dev": ("B5.D1.associate-correspondence", "B5.D2.receipt-construction"), "qual": ("B5.Q1.mutual-contact-transfer", "B5.Q2.reciprocal-exchange")},
    "B6": {"train": ("B6.T1.modal-verb", "B6.T2.negated-modal"), "dev": ("B6.D1.possibility-clause", "B6.D2.conditional"), "qual": ("B6.Q1.reported-uncertainty", "B6.Q2.counterfactual-condition")},
    "B7": {"train": ("B7.T1.corrected-report", "B7.T2.superseded-bulletin"), "dev": ("B7.D1.replaced-entry", "B7.D2.later-correction"), "qual": ("B7.Q1.following-notice", "B7.Q2.subsequent-record")},
    "B8": {"train": ("B8.T1.alias-directed", "B8.T2.pronoun-directed"), "dev": ("B8.D1.direction-negation", "B8.D2.hypothetical-mix"), "qual": ("B8.Q1.attributed-temporal-negation", "B8.Q2.mixed-role-interference")},
}
