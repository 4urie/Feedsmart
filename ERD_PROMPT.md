# FeedSmart ERD — AI Drawing Prompt

Use the following schema description to generate a clean, professional **Entity Relationship Diagram (ERD)** for the **FeedSmart** smart piggery management system. Use **Crow's Foot notation**. Group related tables spatially.

---

## Colour / Theme
- Background: white or very light grey (#F8F9FA).
- Table headers: dark green (#1B5E20) with white text.
- Table body rows: alternate between white and light green (#E8F5E9).
- Relationship lines: dark grey (#37474F).
- Use standard Crow's Foot symbols (|, O, ||, >|, etc.) at line ends.

---

## Tables & Columns

### 1. profiles
**Users of the system — linked to Supabase Auth.**
| Column       | Type          | Notes                          |
|-------------|---------------|----------------------------------|
| id (PK)     | uuid          | FK → auth.users                 |
| username    | text          | NOT NULL, UNIQUE                |
| role        | user_role     | 'admin' or 'caretaker'          |
| is_active   | boolean       | DEFAULT true                    |
| created_at  | timestamptz   | DEFAULT now()                   |
| updated_at  | timestamptz   | DEFAULT now()                   |

### 2. cages
**Pig cages / enclosures. Each cage has one feeder device.**
| Column                | Type        | Notes                          |
|----------------------|-------------|----------------------------------|
| id (PK)              | text        |                                 |
| name                 | text        | NOT NULL                        |
| feeder_id            | text        | UNIQUE — links to IoT feeder    |
| capacity             | integer     | DEFAULT 0, CHECK ≥ 0            |
| feed_consumed_grams  | integer     | DEFAULT 0, CHECK ≥ 0            |
| water_consumed_ml    | integer     | DEFAULT 0, CHECK ≥ 0            |
| daily_feed_target_grams| integer   | DEFAULT 0, CHECK ≥ 0            |
| daily_water_target_ml| integer     | DEFAULT 0, CHECK ≥ 0            |
| created_at           | timestamptz | DEFAULT now()                   |
| updated_at           | timestamptz | DEFAULT now()                   |

### 3. pigs
**Individual pigs identified by RFID ear tags.**
| Column                   | Type          | Notes                             |
|-------------------------|---------------|-------------------------------------|
| rfid (PK)               | text          | RFID tag UID                       |
| name                    | text          | NOT NULL                           |
| breed                   | text          | DEFAULT ''                         |
| age_days                | integer       | DEFAULT 0, CHECK ≥ 0               |
| feeding_status          | feeding_status| 'canEatNow','alreadyFed','nextFeeding' |
| stage                   | pig_stage     | 'starter','grower','lactating'     |
| weight_kg               | numeric(8,2)  | DEFAULT 0, CHECK ≥ 0               |
| cage_id (FK)            | text          | FK → cages.id, ON DELETE SET NULL  |
| weight_history          | jsonb         | DEFAULT '[]'                       |
| vaccinations            | jsonb         | DEFAULT '[]'                       |
| notes                   | text          | DEFAULT ''                         |
| last_fed_at             | timestamptz   |                                    |
| hours_until_next_feeding| integer       | CHECK ≥ 0                          |
| created_at              | timestamptz   | DEFAULT now()                      |
| updated_at              | timestamptz   | DEFAULT now()                      |

### 4. feeding_schedules
**Automated feeding schedules per cage.**
| Column            | Type        | Notes                                |
|------------------|-------------|----------------------------------------|
| id (PK)           | text        |                                        |
| name              | text        | NOT NULL                               |
| cage_id (FK)      | text        | FK → cages.id, ON DELETE CASCADE       |
| hour              | integer     | CHECK 0–23                             |
| minute            | integer     | CHECK 0–59                             |
| grams             | integer     | CHECK ≥ 0                              |
| duration_seconds  | numeric(8,2)| DEFAULT 5, CHECK ≥ 0                   |
| feed_type         | pig_stage   | 'starter','grower','lactating'         |
| enabled           | boolean     | DEFAULT true                           |
| last_triggered_at | timestamptz |                                        |
| created_by (FK)   | uuid        | FK → profiles.id, ON DELETE SET NULL   |
| created_at        | timestamptz | DEFAULT now()                          |
| updated_at        | timestamptz | DEFAULT now()                          |

### 5. feeding_logs
**Record of every feeding event that occurred.**
| Column            | Type            | Notes                                |
|------------------|-----------------|----------------------------------------|
| id (PK)           | text            |                                        |
| timestamp         | timestamptz     | DEFAULT now()                          |
| cage_id (FK)      | text            | FK → cages.id, ON DELETE SET NULL      |
| cage_name         | text            | NOT NULL                               |
| schedule_name     | text            | NOT NULL                               |
| trigger           | feeding_trigger | 'manual' or 'automatic'               |
| status            | feeding_log_status| 'completed' or 'failed'              |
| grams             | integer         | DEFAULT 0, CHECK ≥ 0                   |
| duration_seconds  | numeric(8,2)    | DEFAULT 0, CHECK ≥ 0                   |
| feed_type         | pig_stage       | 'starter','grower','lactating'         |
| motor_on          | boolean         | DEFAULT false                          |
| created_by (FK)   | uuid            | FK → profiles.id, ON DELETE SET NULL   |
| created_at        | timestamptz     | DEFAULT now()                          |

### 6. feed_commands
**Commands dispatched to IoT feeder devices.**
| Column            | Type        | Notes                                |
|------------------|-------------|----------------------------------------|
| id (PK)           | bigserial   | auto-increment                        |
| device_id         | text        | NOT NULL                              |
| cage_id (FK)      | text        | FK → cages.id, ON DELETE SET NULL     |
| feeder_id         | text        |                                        |
| action            | text        | DEFAULT 'feed', CHECK = 'feed'        |
| status            | text        | 'pending','processing','done','failed'|
| grams             | integer     | DEFAULT 0, CHECK ≥ 0                  |
| duration_seconds  | numeric(8,2)| DEFAULT 5, CHECK ≥ 0                  |
| created_at        | timestamptz | DEFAULT now()                         |
| handled_at        | timestamptz |                                        |
| updated_at        | timestamptz | DEFAULT now()                         |

### 7. rfid_scans
**Raw RFID tag scans received from IoT devices.**
| Column       | Type        | Notes                     |
|-------------|-------------|-----------------------------|
| id (PK)      | uuid        | DEFAULT gen_random_uuid()  |
| device_id    | text        | NOT NULL                   |
| uid          | text        | NOT NULL, trimmed length > 0 |
| scanned_at   | timestamptz | DEFAULT now()              |
| created_at   | timestamptz | DEFAULT now()              |

### 8. sensor_current
**Latest sensor snapshot, one row per IoT device.**
| Column          | Type        | Notes                     |
|----------------|-------------|-----------------------------|
| device_id (PK)  | text        |                             |
| ambient_c       | numeric(5,2)| DEFAULT 0                   |
| object_c        | numeric(5,2)| DEFAULT 0                   |
| feed_weight_kg  | numeric(8,2)| DEFAULT 0, CHECK ≥ 0        |
| air_quality_ppm | numeric(8,2)| DEFAULT 0, CHECK ≥ 0        |
| mq135_voltage   | numeric(6,3)| DEFAULT 0, CHECK ≥ 0        |
| updated_at      | timestamptz | DEFAULT now()               |

### 9. sensor_readings
**Historical sensor data (time-series).**
| Column          | Type        | Notes                                |
|----------------|-------------|----------------------------------------|
| id (PK)         | uuid        | DEFAULT gen_random_uuid()             |
| device_id       | text        |                                        |
| cage_id (FK)    | text        | FK → cages.id, ON DELETE SET NULL     |
| feed_level      | numeric(5,2)| DEFAULT 0, CHECK 0–100 (%)            |
| water_level     | numeric(5,2)| DEFAULT 0, CHECK 0–100 (%)            |
| temperature     | numeric(5,2)| DEFAULT 0                              |
| humidity        | numeric(5,2)| DEFAULT 0, CHECK 0–100 (%)            |
| air_quality_ppm | numeric(8,2)| DEFAULT 0, CHECK ≥ 0                  |
| ambient_c       | numeric(5,2)|                                        |
| object_c        | numeric(5,2)|                                        |
| feed_weight_kg  | numeric(8,2)| CHECK ≥ 0                             |
| mq135_voltage   | numeric(6,3)| CHECK ≥ 0                             |
| timestamp       | timestamptz | DEFAULT now()                          |
| created_at      | timestamptz | DEFAULT now()                          |

### 10. alerts
**System alerts & notifications.**
| Column              | Type          | Notes                                |
|--------------------|---------------|----------------------------------------|
| id (PK)             | uuid          | DEFAULT gen_random_uuid()             |
| type                | alert_type    | ENUM (7 values, see below)            |
| message             | text          | NOT NULL                              |
| severity            | alert_severity| 'info','warning','critical'           |
| acknowledged        | boolean       | DEFAULT false                         |
| acknowledged_by (FK)| uuid          | FK → profiles.id, ON DELETE SET NULL  |
| acknowledged_at     | timestamptz   |                                        |
| timestamp           | timestamptz   | DEFAULT now()                          |

### 11. power_statuses
**Power system readings (solar/battery/grid).**
| Column          | Type        | Notes                              |
|----------------|-------------|--------------------------------------|
| id (PK)         | uuid        | DEFAULT gen_random_uuid()           |
| source          | power_source| 'solar','battery','grid'            |
| battery_percent | integer     | CHECK 0–100                         |
| solar_watts     | numeric(8,2)| DEFAULT 0, CHECK ≥ 0                |
| online          | boolean     | DEFAULT true                        |
| timestamp       | timestamptz | DEFAULT now()                        |

### 12. devices
**IoT device registry & heartbeats.**
| Column           | Type        | Notes                     |
|-----------------|-------------|-----------------------------|
| device_id (PK)   | text        |                             |
| name             | text        | DEFAULT ''                  |
| last_seen_at     | timestamptz | DEFAULT now()               |
| firmware_version | text        |                             |
| battery_percent  | integer     | CHECK 0–100                |
| online           | boolean     | DEFAULT true                |
| created_at       | timestamptz | DEFAULT now()               |
| updated_at       | timestamptz | DEFAULT now()               |

### 13. daily_consumption
**Aggregated daily feed & water consumption.**
| Column       | Type        | Notes                     |
|-------------|-------------|-----------------------------|
| date (PK)    | date        |                             |
| feed_grams   | integer     | DEFAULT 0, CHECK ≥ 0        |
| water_ml     | integer     | DEFAULT 0, CHECK ≥ 0        |
| created_at   | timestamptz | DEFAULT now()               |
| updated_at   | timestamptz | DEFAULT now()               |

### 14. audit_logs
**Immutable activity/audit trail (all user actions).**
| Column          | Type        | Notes                                |
|----------------|-------------|----------------------------------------|
| id (PK)         | uuid        | DEFAULT gen_random_uuid()             |
| actor_id (FK)   | uuid        | FK → profiles.id, ON DELETE SET NULL  |
| actor_username  | text        |                                        |
| actor_role      | user_role   |                                        |
| action          | text        | NOT NULL (e.g. 'create_pig', 'trigger_feeding') |
| entity_type     | text        | NOT NULL (e.g. 'pig','feeding_schedule') |
| entity_id       | text        |                                        |
| entity_name     | text        |                                        |
| details         | jsonb       | DEFAULT '{}'                           |
| created_at      | timestamptz | DEFAULT now()                          |

### 15. task_handover_logs
**Shift handover / task notes between caretakers.**
| Column              | Type        | Notes                                  |
|--------------------|-------------|------------------------------------------|
| id (PK)             | uuid        | DEFAULT gen_random_uuid()               |
| note                | text        | NOT NULL, trimmed length > 0            |
| cage_id (FK)        | text        | FK → cages.id, ON DELETE SET NULL        |
| pig_rfid (FK)       | text        | FK → pigs.rfid, ON DELETE SET NULL       |
| created_by (FK)     | uuid        | FK → profiles.id, ON DELETE SET NULL     |
| created_by_username | text        |                                          |
| created_by_role     | user_role   |                                          |
| created_at          | timestamptz | DEFAULT now()                            |

---

## Enums

| Enum Name         | Values                                                |
|------------------|-------------------------------------------------------|
| user_role         | admin, caretaker                                      |
| pig_stage         | starter, grower, lactating                            |
| feeding_status    | canEatNow, alreadyFed, nextFeeding                    |
| feeding_trigger   | manual, automatic                                     |
| feeding_log_status| completed, failed                                     |
| alert_severity    | info, warning, critical                               |
| alert_type        | feedLow, waterLow, highTemperature, feedingMissed, airQualityBad, powerFallback, offlineAutonomous |
| power_source      | solar, battery, grid                                  |

---

## Relationships (for Crow's Foot notation)

Use this format: **SourceTable (||--o< DestTable : FK_column)** where `||` = one, `o<` = zero-or-many, `>|` = exactly-one, `o|` = zero-or-one.

1. **profiles ||--o< feeding_schedules** : created_by (a user creates 0..N schedules)
2. **profiles ||--o< feeding_logs** : created_by (a user triggers 0..N feedings)
3. **profiles ||--o< alerts** : acknowledged_by (a user acknowledges 0..N alerts)
4. **profiles ||--o< audit_logs** : actor_id (a user performs 0..N actions)
5. **profiles ||--o< task_handover_logs** : created_by (a user writes 0..N handover notes)
6. **cages ||--o< pigs** : cage_id (a cage houses 0..N pigs)
7. **cages ||--o< feeding_schedules** : cage_id (a cage has 0..N schedules)
8. **cages ||--o< feeding_logs** : cage_id (a cage has 0..N feeding records)
9. **cages ||--o< feed_commands** : cage_id (a cage receives 0..N feed commands)
10. **cages ||--o< sensor_readings** : cage_id (a cage has 0..N sensor readings)
11. **cages ||--o< task_handover_logs** : cage_id (a cage has 0..N handover notes)
12. **pigs ||--o< task_handover_logs** : pig_rfid (a pig appears in 0..N handover notes)

---

## Spatial Layout Suggestion

Arrange the 15 tables in 4 groups from left to right:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        FEEDSMART DATABASE ERD                               │
│                                                                              │
│  [IDENTITY]          [FARM OPERATIONS]       [IOT & SENSORS]    [LOGGING]   │
│                                                                              │
│   profiles ───────────────────────────────────────────────► audit_logs      │
│      │                    cages                                        │     │
│      │                   │    │                                        │     │
│      │              ┌────┘    └─────┐                                   │     │
│      │              ▼               ▼                                  │     │
│      ├──────► feeding_schedules   pigs                               │     │
│      │              │               │                                  │     │
│      │              ▼               │                                  │     │
│      ├──────► feeding_logs          │                                  │     │
│      │                             │                                  │     │
│      ├──────► feed_commands ◄──────┘ (via cages.feeder_id)            │     │
│      │                                                                 │     │
│      │                         sensor_current                         │     │
│      │                         sensor_readings ◄─── cages              │     │
│      │                         rfid_scans ◄──────── pigs.rfid          │     │
│      │                         devices                                │     │
│      │                         power_statuses                         │     │
│      │                                                                 │     │
│      ├──────────────────────────────────────────────────► alerts       │     │
│      │                                                                 │     │
│      └──────────────────────────────────────────────────► task_handover_logs  │
│                              daily_consumption (standalone aggregate)       │
└─────────────────────────────────────────────────────────────────────────────┘
```

**Self-contained tables** (no FKs to other tables): `devices`, `power_statuses`, `rfid_scans`, `sensor_current`, `daily_consumption` — place these near the right side as leaf nodes.

---

## Additional Notes for the Diagram

- Mark `profiles.id` as **FK → auth.users** (Supabase-managed table — show as an external reference with a dashed line or a note outside the diagram boundary).
- The `cages.feeder_id` column is UNIQUE and is used to link `feed_commands` to `cages` via a trigger — draw a **dashed relationship line** from `feed_commands.feeder_id` to `cages.feeder_id` with a note: "resolved via trigger".
- `sensor_current` is a **1:1 device snapshot** table (one row per device). Show it as linked to `devices.device_id` conceptually (no formal FK).
- `daily_consumption` is a standalone **aggregate/materialized table** — mark it with a dotted border or "aggregate" label.
- Add a legend box in the bottom-right corner explaining the Crow's Foot symbols used (one, many, zero-or-one, zero-or-many, exactly-one).
- Title the diagram: **"FeedSmart — Smart Piggery Management System ERD"**
- Add a subtitle: **"Supabase (PostgreSQL) — 15 tables, 8 enum types"**

---

## Output Format

Produce one clean, readable ERD image (SVG or PNG). Ensure table names are bold, PK columns are underlined, and FK columns are marked with **(FK)**. The diagram should fit on a single large canvas (e.g. 3840×2160 or landscape A2 equivalent).
