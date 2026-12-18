# Koach exercise library and muscle map (v0.1 draft)

Seed data for the planner, the muscle volume tracker and the anatomy view. The exercise list covers the standard gym movements (cross-checked against the exercise coverage of *Strength Training Anatomy*, 2nd ed.); muscle tags are written from standard functional anatomy in our own words. No illustrations or text from the book are used.

Tag rule: **primary** muscles get 1.0 set credit, **secondary** get 0.5. Stabilisers are not tagged.

## Muscle regions (anatomy view and volume tracking)

| Group | Region ids |
| --- | --- |
| Chest | chest_upper, chest_mid, chest_lower |
| Shoulders | delts_front, delts_side, delts_rear, rotator_cuff |
| Arms | biceps, brachialis, triceps_long, triceps_lateral_medial, forearm_flexors, forearm_extensors |
| Back | lats, traps_upper, traps_mid_lower, rhomboids, teres_major, erectors |
| Core | abs_rectus, obliques, transverse_abdominis, hip_flexors |
| Hips | glute_max, glute_med_min, adductors, abductors_tfl |
| Legs | quads (rectus_femoris, vastus), hamstrings, calves_gastrocnemius, calves_soleus, tibialis |
| Neck | neck |

## Exercises

`P` = primary, `S` = secondary. Equipment: BB barbell, DB dumbbell, CB cable, MC machine, BW bodyweight, EZ curl bar.

### Arms
| id | Exercise | Eq | P | S |
| --- | --- | --- | --- | --- |
| db_curl_supinating | Dumbbell curl (supinating) | DB | biceps | brachialis, forearm_flexors |
| concentration_curl | Concentration curl | DB | biceps | brachialis |
| hammer_curl | Hammer curl | DB | brachialis, forearm_extensors (brachioradialis) | biceps |
| cable_curl_low | Low-pulley curl | CB | biceps | brachialis |
| cable_curl_high | High-pulley curl (double biceps) | CB | biceps | brachialis |
| bb_curl | Barbell curl | BB | biceps | brachialis, forearm_flexors |
| machine_curl | Machine curl | MC | biceps | brachialis |
| preacher_curl | Preacher curl | EZ/MC | biceps (short head bias), brachialis | |
| reverse_curl | Reverse-grip curl | BB/EZ | brachialis, forearm_extensors | biceps |
| wrist_curl | Wrist curl | BB/DB | forearm_flexors | |
| reverse_wrist_curl | Reverse wrist curl | BB/DB | forearm_extensors | |
| pushdown | Triceps push-down | CB | triceps_lateral_medial | triceps_long |
| reverse_pushdown | Reverse-grip push-down | CB | triceps_lateral_medial | forearm_extensors |
| one_arm_reverse_pushdown | One-arm reverse push-down | CB | triceps_lateral_medial | |
| lying_triceps_ext | Lying triceps extension (skull crusher) | EZ/BB | triceps_long, triceps_lateral_medial | |
| db_lying_triceps_ext | Dumbbell lying triceps extension | DB | triceps_long, triceps_lateral_medial | |
| overhead_triceps_ext_1arm | One-arm overhead dumbbell extension | DB | triceps_long | triceps_lateral_medial |
| overhead_triceps_ext_seated | Seated overhead dumbbell or EZ extension | DB/EZ | triceps_long | triceps_lateral_medial |
| overhead_cable_ext | Overhead cable extension | CB | triceps_long | triceps_lateral_medial |
| kickback | Triceps kickback | DB/CB | triceps_lateral_medial | triceps_long |
| bench_dip | Bench dip | BW | triceps_lateral_medial | delts_front, chest_lower |

### Shoulders
| id | Exercise | Eq | P | S |
| --- | --- | --- | --- | --- |
| bb_ohp | Standing barbell overhead press | BB | delts_front | delts_side, triceps_lateral_medial, traps_upper |
| seated_bb_press | Seated barbell press (front) | BB | delts_front | delts_side, triceps_lateral_medial |
| seated_db_press | Seated dumbbell shoulder press | DB | delts_front | delts_side, triceps_lateral_medial |
| machine_shoulder_press | Machine shoulder press | MC | delts_front | delts_side, triceps_lateral_medial |
| arnold_press | Arnold press | DB | delts_front | delts_side, triceps_lateral_medial |
| db_lateral_raise | Dumbbell lateral raise | DB | delts_side | traps_upper, delts_front |
| cable_lateral_raise | Low-pulley lateral raise | CB | delts_side | traps_upper |
| side_lying_lateral | Side-lying lateral raise | DB | delts_side | |
| machine_lateral_raise | Machine lateral raise | MC | delts_side | |
| db_front_raise | Front raise | DB/BB/CB | delts_front | chest_upper |
| rear_delt_fly_db | Bent-over rear-delt raise | DB | delts_rear | rhomboids, traps_mid_lower |
| rear_delt_fly_cable | Cable rear-delt fly | CB | delts_rear | rhomboids |
| reverse_pec_deck | Reverse pec deck | MC | delts_rear | rhomboids, traps_mid_lower |
| face_pull | Face pull | CB | delts_rear, rotator_cuff | traps_mid_lower, rhomboids |
| upright_row | Upright row (wide grip) | BB/CB | delts_side, traps_upper | biceps |
| external_rotation | Cable or band external rotation | CB | rotator_cuff | delts_rear |

### Chest
| id | Exercise | Eq | P | S |
| --- | --- | --- | --- | --- |
| bb_bench | Barbell bench press | BB | chest_mid | chest_upper, chest_lower, delts_front, triceps_lateral_medial |
| incline_bb_press | Incline barbell press | BB | chest_upper | delts_front, triceps_lateral_medial |
| decline_bb_press | Decline press | BB | chest_lower | triceps_lateral_medial, delts_front |
| close_grip_bench | Close-grip bench press | BB | triceps_lateral_medial, triceps_long | chest_mid, delts_front |
| db_bench | Dumbbell bench press | DB | chest_mid | delts_front, triceps_lateral_medial |
| incline_db_press | Incline dumbbell press | DB | chest_upper | delts_front, triceps_lateral_medial |
| machine_chest_press | Machine chest press | MC | chest_mid | delts_front, triceps_lateral_medial |
| push_up | Push-up | BW | chest_mid | delts_front, triceps_lateral_medial, abs_rectus |
| chest_dip | Parallel bar dip (leaning forward) | BW | chest_lower, triceps_lateral_medial | delts_front |
| db_fly | Dumbbell fly | DB | chest_mid | delts_front |
| incline_db_fly | Incline dumbbell fly | DB | chest_upper | delts_front |
| pec_deck | Pec deck fly | MC | chest_mid | delts_front |
| cable_crossover | Cable crossover (high to low) | CB | chest_lower, chest_mid | delts_front |
| cable_fly_low_high | Cable fly (low to high) | CB | chest_upper | delts_front |
| db_pullover | Dumbbell pullover | DB | chest_mid, lats | triceps_long, teres_major |

### Back
| id | Exercise | Eq | P | S |
| --- | --- | --- | --- | --- |
| chin_up | Chin-up (supinated) | BW | lats | biceps, teres_major, rhomboids |
| pull_up | Pull-up (pronated, wide) | BW | lats, teres_major | biceps, rhomboids, traps_mid_lower |
| lat_pulldown | Lat pull-down (front) | CB | lats | teres_major, biceps, rhomboids |
| close_grip_pulldown | Close-grip (V-bar) pull-down | CB | lats | biceps, rhomboids |
| straight_arm_pulldown | Straight-arm pull-down | CB | lats, teres_major | triceps_long |
| seated_cable_row | Seated cable row | CB | lats, rhomboids, traps_mid_lower | delts_rear, biceps |
| one_arm_db_row | One-arm dumbbell row | DB | lats | rhomboids, delts_rear, biceps |
| bb_row | Bent-over barbell row | BB | lats, rhomboids, traps_mid_lower | delts_rear, biceps, erectors |
| t_bar_row | T-bar row | BB/MC | lats, rhomboids, traps_mid_lower | delts_rear, biceps |
| chest_supported_row | Chest-supported row | MC/DB | rhomboids, traps_mid_lower, lats | delts_rear |
| deadlift | Conventional deadlift | BB | glute_max, hamstrings, erectors | quads, traps_upper, forearm_flexors, adductors |
| sumo_deadlift | Sumo deadlift | BB | glute_max, adductors, quads | hamstrings, erectors |
| rdl | Romanian / stiff-legged deadlift | BB/DB | hamstrings, glute_max | erectors, adductors |
| back_extension | Back extension (45 deg) | BW | erectors, glute_max | hamstrings |
| machine_back_extension | Machine torso extension | MC | erectors | glute_max |
| bb_shrug | Barbell shrug | BB | traps_upper | forearm_flexors |
| db_shrug | Dumbbell shrug | DB | traps_upper | forearm_flexors |
| machine_shrug | Machine shrug | MC | traps_upper | |

### Legs
| id | Exercise | Eq | P | S |
| --- | --- | --- | --- | --- |
| back_squat | Back squat | BB | quads, glute_max | adductors, erectors, hamstrings |
| front_squat | Front squat | BB | quads | glute_max, abs_rectus, erectors |
| goblet_squat | Goblet / dumbbell squat | DB | quads, glute_max | adductors |
| hack_squat | Hack squat | MC | quads | glute_max |
| leg_press | Angled leg press | MC | quads, glute_max | adductors, hamstrings |
| bulgarian_split_squat | Bulgarian split squat | DB | quads, glute_max | adductors, glute_med_min |
| lunge | Walking or static lunge | DB/BB | quads, glute_max | adductors, hamstrings, glute_med_min |
| leg_extension | Leg extension | MC | quads | |
| lying_leg_curl | Lying leg curl | MC | hamstrings | calves_gastrocnemius |
| seated_leg_curl | Seated leg curl | MC | hamstrings | |
| standing_leg_curl | Standing one-leg curl | MC | hamstrings | calves_gastrocnemius |
| good_morning | Good morning | BB | hamstrings, erectors | glute_max |
| cable_adduction | Cable adduction | CB | adductors | |
| machine_adduction | Machine adduction | MC | adductors | |
| standing_calf_raise | Standing calf raise | MC/BB | calves_gastrocnemius | calves_soleus |
| single_leg_calf_raise | One-leg calf raise | DB/BW | calves_gastrocnemius | calves_soleus |
| seated_calf_raise | Seated calf raise | MC | calves_soleus | calves_gastrocnemius |
| tibialis_raise | Tibialis raise | BW | tibialis | |

### Glutes
| id | Exercise | Eq | P | S |
| --- | --- | --- | --- | --- |
| hip_thrust | Barbell hip thrust | BB/MC | glute_max | hamstrings, quads |
| glute_bridge | Floor bridge | BW/BB | glute_max | hamstrings |
| cable_kickback | Cable glute kickback | CB | glute_max | hamstrings |
| machine_hip_extension | Machine hip extension | MC | glute_max | hamstrings |
| cable_hip_abduction | Standing cable hip abduction | CB | glute_med_min | abductors_tfl |
| machine_hip_abduction | Seated machine hip abduction | MC | glute_med_min, abductors_tfl | |
| side_lying_abduction | Side-lying hip abduction | BW | glute_med_min | abductors_tfl |

### Core
| id | Exercise | Eq | P | S |
| --- | --- | --- | --- | --- |
| crunch | Crunch | BW | abs_rectus | obliques |
| cable_crunch | Kneeling cable crunch | CB | abs_rectus | obliques |
| machine_crunch | Machine crunch | MC | abs_rectus | obliques |
| sit_up | Sit-up / incline sit-up | BW | abs_rectus, hip_flexors | obliques |
| hanging_leg_raise | Hanging leg raise | BW | abs_rectus, hip_flexors | obliques |
| lying_leg_raise | Lying or incline leg raise | BW | abs_rectus, hip_flexors | |
| plank | Plank | BW | transverse_abdominis, abs_rectus | obliques |
| side_bend | Dumbbell side bend | DB | obliques | |
| roman_chair_side_bend | Roman chair side bend | BW | obliques | erectors |
| cable_woodchop | Cable woodchop | CB | obliques | abs_rectus |
| pallof_press | Pallof press (anti-rotation) | CB | obliques, transverse_abdominis | |
| machine_rotation | Machine trunk rotation | MC | obliques | |

## Joint safety rules for the planner

These go into the planner skill and the guided workout cues.

- **Shoulders:** the shoulder is mobile and less stable than the hip, so tendon irritation from overuse is common. Prefer presses in front of the head over behind-the-neck presses and pulldowns. Keep lateral raises to about shoulder height, slightly in front of the body. Balance pressing with rear-delt and rotator cuff work (face pulls, external rotations). Anyone who logs shoulder pain gets those swaps automatically.
- **Lower back:** keep a neutral or slightly arched lumbar spine on squats, deadlifts, rows and good mornings; never round under load. Cue a big breath and braced abs before each heavy rep. A logged disc or spine issue removes heavy spinal loading (back squat, deadlift, good morning, bent-over row) in favour of supported options (leg press, hack squat, chest-supported row, hip thrust).
- **Knees:** control lunges and split squats, especially the lowering phase and any twisting; avoid fast uncontrolled knee extension under load.
- **Elbows:** close-grip and very heavy pressing, and skull crushers, can irritate elbows; swap to cable or dumbbell variants when elbow pain is logged.
- **Tendon tears (pec, biceps, triceps, hamstring):** most happen on very heavy eccentrics or explosive starts without a warm-up. Always ramp up on the first compound, and avoid true 1-rep maxes unless the user asks.
- **Hips:** hip mobility varies a lot between people; squat depth and stance width follow what the user can do pain-free, not a fixed rule.
