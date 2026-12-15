# Ontology Compatibility Matrix (Phase D5)

**DV Target Classes:** `Person`, `Organization`, `Place`, `NamedArtifact`, `NonEntity`  
**Mapping Version:** `dv-ontology-map-v1.0`

## 1. Compatibility Disposition Table

| Source Corpus | `Person` | `Organization` | `Place` | `NamedArtifact` | `ENTITY_TYPE_UNKNOWN` | `ENTITY_OUT_OF_ONTOLOGY` | `UNANNOTATED` (Preserved Native) |
|---|---|---|---|---|---|---|---|
| **Few-NERD** | `person-*` (`EXACT`) | `organization-*` (`EXACT`) | `location-*` (`EXACT`), `building-*` (`CONDITIONAL`) | `art-*` (`COARSE`), `product-software/game/ship/car/airplane/train/weapon/other` (`CONDITIONAL`) | — | `event-*`, `other-*`, `product-food` | Non-named NPs (`EXPLICITLY_EXCLUDED`) |
| **GUM V12.2.0** | `person` w/ `named_entity` (`EXACT`) | `organization` w/ `named_entity` (`EXACT`) | `place` w/ `named_entity` (`EXACT`) | `object` w/ `named_entity` (`CONDITIONAL`) | — | `abstract`, `event`, `time`, `substance`, `animal`, `plant` (`named_entity`) | All `common_nominal` and `pronominal_mention` spans |
| **WNUT 2017** | `person` (`EXACT`) | `corporation` (`COARSE`), `group` (`CONDITIONAL`) | `location` (`EXACT`) | `creative-work` (`COARSE`), `product` (`CONDITIONAL`) | — | — | Non-named NPs (`EXPLICITLY_EXCLUDED`) |
| **LitBank** | `PER` w/ `named_entity` (`EXACT`) | `ORG` w/ `named_entity` (`EXACT`) | `GPE`, `LOC` (`EXACT`), `FAC` (`CONDITIONAL`) | `VEH` w/ `named_entity` (`CONDITIONAL`) | — | — | All `common_nominal` spans (`the boy`, `the streets`) |
| **CrossNER** | `person`, `researcher`, `scientist`, `politician`, `musicalartist`, `writer` | `organisation`, `university`, `politicalparty`, `band` | `country`, `location` (`EXACT`) | `product`, `programlang`, `algorithm`, `book`, `poem`, `song`, `album`, `magazine`, `academicjournal` (`CONDITIONAL`) | `misc` (`AMBIGUOUS_MAPPING`) | `metrics`, `task`, `field`, `discipline`, `theory`, `chemicalcompound`, `chemicalelement`, `enzyme`, `protein`, `astronomicalobject`, `award`, `event`, `election`, `literarygenre`, `musicgenre`, `musicalinstrument` | Non-named NPs (`EXPLICITLY_EXCLUDED`) |
| **MultiCoNER V2 EN** | `Scientist`, `Artist`, `Athlete`, `Politician`, `Cleric`, `SportsManager`, `OtherPER` | `ORG`, `PublicCorp`, `PrivateCorp`, `AerospaceManufacturer`, `CarManufacturer`, `MusicalGRP`, `SportsGRP` | `HumanSettlement`, `OtherLOC`, `Facility`, `Station` | `VisualWork`, `MusicalWork`, `WrittenWork`, `ArtWork`, `Software`, `Vehicle`, `OtherPROD` | — | `Clothing`, `Food`, `Drink`, `Disease`, `Symptom`, `AnatomicalStructure`, `Medication/Vaccine`, `MedicalProcedure` | Non-named NPs (`EXPLICITLY_EXCLUDED`) |

## 2. Separation of Supervision Responsibilities

Every Discovery Virus view observation preserves both `native_label` and `dv_disposition`:
- `ENTITY_TYPED`: Valid entity + supported DV class (`Person`, `Organization`, `Place`, `NamedArtifact`).
- `ENTITY_TYPE_UNKNOWN`: Valid entity whose semantic category is unresolved (`CrossNER:misc`).
- `ENTITY_OUT_OF_ONTOLOGY`: Valid entity belonging to an unsupported category (`Disease`, `Event`, `Time`, `ChemicalCompound`, etc.).
- `NON_ENTITY`: Independently supported negative span inside a `COMPLETE_WITHIN_DECLARED_SCOPE` document where no entity/referent overlaps.
- `PARTIAL_BOUNDARY`: Contrastive interval overlapping a valid entity without matching exact boundaries.
- `UNANNOTATED`: Common nominal or pronominal referring expression (or unannotated NP outside named-only contract scope).
- `AMBIGUOUS`: Boundary or type ambiguity preserved without forced resolution.
