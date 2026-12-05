class_name MemphisLines
extends RefCounted
## Randomized GTA-style R-rated Memphis flavor. No slurs, no hate speech.
## Death keys are the FormDefs.DEATH_* strings so existing comparisons stay intact.


static func pick(options: Array) -> String:
	if options.is_empty():
		return ""
	return str(options[randi() % options.size()])


static func death_for_player(reason: String) -> String:
	return pick(_death_you(reason))


static func death_for_feed(reason: String, victim: String, killer: String = "") -> String:
	var name := victim.strip_edges()
	if name.is_empty():
		name = "Some poor bastard"
	var line := pick(_death_feed(reason, name))
	if not killer.strip_edges().is_empty() and killer.strip_edges() != name:
		if not line.ends_with("."):
			line += "."
		line += " Courtesy of %s." % killer.strip_edges()
	return line


static func _death_you(reason: String) -> Array:
	match reason:
		FormDefs.DEATH_ALTIMA:
			return [
				"An Altima with no bumper just folded your ass like a cheap lawn chair.",
				"You got Altima'd so hard your insurance filed a restraining order.",
				"A 2009 Altima with a missing hubcap made you a hood ornament. Classy.",
			]
		FormDefs.DEATH_KAREN:
			return [
				"A white SUV named Karen just ended you and asked to speak to the mothership.",
				"You got HOA'd. The Karen barely slowed down, just blinked and kept going to Costco.",
				"A suburban SUV turned you into a speed bump and filed a complaint about the blood.",
			]
		FormDefs.DEATH_ROADKILL:
			return [
				"You became a new pothole filling on Poplar. Congratulations, civic hero.",
				"Something with a motor turned you into a red smear. Walk much?",
				"Roadkill. In Memphis that's just a season, and you're in it.",
			]
		FormDefs.DEATH_TREE:
			return [
				"You challenged a magnolia and the magnolia filed you under 'stupid.'",
				"That tree has been here since Elvis. You lasted one (1) second.",
				"You wrapped yourself around a trunk like a horny teenager. The tree is unmoved.",
			]
		FormDefs.DEATH_POTHOLE:
			return [
				"You ate shit in a pothole the size of a kiddie pool. The city sends its regards.",
				"The pothole won. It always wins. This is Memphis, baby.",
				"You discovered the unofficial entrance to hell. It's a crater on Lamar.",
			]
		FormDefs.DEATH_PROPANE:
			return [
				"You Darwin-awarded yourself with a propane tank. Closed casket, champ.",
				"Propane said 'hold my beer' and painted the block with your guts.",
				"You kissed a grill and it kissed back with a fireball. Romantic.",
			]
		FormDefs.DEATH_HOUSE:
			return [
				"You crashed into a house and the house did not flinch. Stay in school.",
				"That porch just caught your whole personality. HOA's gonna be pissed.",
				"You tried to shortcut through someone's living room. They're calling their cousin.",
			]
		FormDefs.DEATH_BUS:
			return [
				"A MATA bus turned you into a speed bump. Welcome to Memphis, bitch.",
				"MATA said move. You did not move. Now you're a cautionary tale.",
				"Folded by public transit. The driver didn't even spill his Faygo.",
			]
		FormDefs.DEATH_TRUCK:
			return [
				"A truck totaled you like a clearance Altima at a buy-here-pay-here lot.",
				"You lost a game of chicken with a pickup. The pickup was not playing.",
				"That truck bed just made you luggage. Hope you like windburn.",
			]
		FormDefs.DEATH_SELF_DETONATE:
			return [
				"You detonated on purpose. Absolute legend. The coroner needs a mop and a cigarette.",
				"You went out like a propane prophet. Respect, you beautiful maniac.",
				"Self-destructed in public. The mothership is taking notes and so is the fire department.",
			]
		FormDefs.DEATH_ABDUCTED:
			return [
				"The mothership probed you like a cheap date on Beale. Don't forget to wipe.",
				"You got abducted. Enjoy the anal probe, the complimentary tote bag, and the trauma.",
				"Beamed up, pants down. Tell the aliens Midtown parking still sucks.",
			]
		FormDefs.DEATH_TIGER:
			return [
				"The Memphis Tiger used you as a lunch special. Extra rare, hold the dignity.",
				"You got tiger-spanked at the zoo. Nature's horny and you're protein.",
				"The tiger did not care about your dreams. You were an appetizer with legs.",
			]
		FormDefs.DEATH_BEAR:
			return [
				"The Memphis Grizzly Bear had you for lunch and asked for sauce.",
				"A bear folded you like a lawn chair behind the zoo gift shop.",
				"You picked a fight with a Grizzly. The scoreboard is not pretty.",
			]
		FormDefs.DEATH_ANIMAL_VEHICLE:
			return [
				"Roadkill at the zoo. Even the peacocks are laughing.",
				"You got flattened in an exhibit. That's a new one for the docents.",
				"The zoo wants its walkway back. You're currently occupying it as a stain.",
			]
		FormDefs.DEATH_ANIMAL_FIGHT:
			return [
				"Nature is metal at the Memphis Zoo and you were the drum fill.",
				"The animals settled it the old-fashioned way. You lost.",
				"You brought fists to a claw fight. Bold. Fatal. Iconic.",
			]
		FormDefs.DEATH_HUMAN_VEHICLE:
			return [
				"Jaywalking in Memphis. Bold. Also: paste.",
				"You crossed Poplar like you paid taxes here. You did not.",
				"A car introduced your hips to your shoulders. Walk the bridge next time.",
			]
		FormDefs.DEATH_HUMAN_EATEN:
			return [
				"Something ate you. It wasn't from around here, and it didn't leave leftovers.",
				"You got snacked on by a tourist with too many teeth. Nutritious, apparently.",
				"An alien packed you into a doggy bag. Midtown never saw it coming.",
			]
		_:
			if reason.is_empty():
				return ["You died. Memphis shrugged and kept driving."]
			return [reason]
	return [reason]


static func _death_feed(reason: String, name: String) -> Array:
	match reason:
		FormDefs.DEATH_ALTIMA:
			return [
				"%s just got Altima'd into next week. No bumper, no mercy." % name,
				"An Altima folded %s like a lawn chair on Summer Ave." % name,
				"%s is now a hood ornament. The Altima is already at a red light, smoking." % name,
			]
		FormDefs.DEATH_KAREN:
			return [
				"A Karen in a white SUV folded %s like a yoga mat in a Costco parking lot." % name,
				"%s got HOA'd by a suburban SUV that did not even put the phone down." % name,
			]
		FormDefs.DEATH_ROADKILL:
			return [
				"%s is fresh roadkill. Watch your step on Poplar." % name,
				"Something motorized turned %s into a cautionary smear." % name,
			]
		FormDefs.DEATH_TREE:
			return [
				"%s picked a fight with a tree. The tree is fine." % name,
				"%s tried to date a magnolia. The magnolia said no." % name,
			]
		FormDefs.DEATH_POTHOLE:
			return [
				"The pothole won again. %s sends along their dignity." % name,
				"%s discovered a new crater on Lamar. Head first." % name,
			]
		FormDefs.DEATH_PROPANE:
			return [
				"%s just won a Darwin Award courtesy of propane." % name,
				"%s kissed a grill and became a neighborhood anecdote." % name,
			]
		FormDefs.DEATH_HOUSE:
			return [
				"%s used a house as a brake pad. The house is unimpressed." % name,
				"%s redecorated a porch with their own bodywork." % name,
			]
		FormDefs.DEATH_BUS:
			return [
				"MATA said move. %s is now a speed bump with a name." % name,
				"A city bus folded %s and didn't even brake. Public transit, baby." % name,
			]
		FormDefs.DEATH_TRUCK:
			return [
				"A truck totaled %s like a clearance-lot lemon." % name,
				"%s lost a stare-down with a pickup. The pickup did not blink." % name,
			]
		FormDefs.DEATH_SELF_DETONATE:
			return [
				"%s detonated on purpose. The fire department needs a cigarette." % name,
				"%s went out like a propane prophet. Respect." % name,
			]
		FormDefs.DEATH_ABDUCTED:
			return [
				"%s got probed like a cheap date on Beale. The mothership says hey." % name,
				"Beamed up: %s. Pants status: disputed." % name,
			]
		FormDefs.DEATH_TIGER:
			return [
				"The Memphis Tiger had %s for lunch. Extra rare." % name,
				"%s just became zoo protein. The tiger looks satisfied." % name,
			]
		FormDefs.DEATH_BEAR:
			return [
				"The Grizzly Bear packed %s up and asked for sauce." % name,
				"%s picked a fight with a bear. The bear kept the receipt." % name,
			]
		FormDefs.DEATH_ANIMAL_VEHICLE:
			return [
				"Roadkill at the zoo: %s. Even the peacocks are talking." % name,
			]
		FormDefs.DEATH_ANIMAL_FIGHT:
			return [
				"Nature is metal and %s was the cymbal crash." % name,
			]
		FormDefs.DEATH_HUMAN_VEHICLE:
			return [
				"%s jaywalked in Memphis. The pavement filed a report." % name,
			]
		FormDefs.DEATH_HUMAN_EATEN:
			return [
				"Something not from around here packed %s into a doggy bag." % name,
			]
		_:
			return ["%s died. %s" % [name, reason]]
	return ["%s died. %s" % [name, reason]]


static func stunt(key: String, actor: String) -> String:
	var n := actor if not actor.strip_edges().is_empty() else "Somebody"
	match key:
		"first_atm":
			return pick([
				"%s just knocked up an ATM and it had triplets. Bags everywhere." % n,
				"%s rammed an ATM like it owed child support. Cash stacks everywhere." % n,
				"%s made an ATM climax all over the sidewalk. The bank is crying." % n,
			])
		"human_eaten":
			return pick([
				"%s ate a human. It wasn't from around here, and it needed salt." % n,
				"%s packed a tourist into a doggy bag. Protein is protein." % n,
				"%s just committed a felony snack. The mothership is proud." % n,
			])
		"bus_squash":
			return pick([
				"MATA said move. %s just turned some poor bastard into a speed bump and fed the Pyramid." % n,
				"%s used a city bus like a rolling divorce settlement. Charge well earned." % n,
				"Public transit, baby. %s folded a body and didn't even spill the Faygo." % n,
			])
		"pothole_win":
			return pick([
				"The pothole won, and %s forwarded the victim's dignity to the Beacon." % n,
				"%s let a Lamar Avenue crater do the dirty work. 15 charge, no remorse." % n,
				"Memphis infrastructure just catch-wrestled a car for %s. The city finally did something right." % n,
			])
		"vault_heist":
			return pick([
				"%s just banked the run's first vault. The Pyramid sat up a little straighter." % n,
				"%s dropped a vault on the pad and the Beacon actually noticed." % n,
				"First vault of the run, courtesy of %s. Heavy money, heavier vibes." % n,
			])
		"house_robbed":
			return pick([
				"%s robbed a Big House. The Pyramid does not judge. The neighbors definitely do." % n,
				"%s just cleaned out a Midtown stash house like a horny raccoon with a plan." % n,
				"%s walked out of a Big House with the vaults and zero shame. Iconic criminal." % n,
			])
		"self_detonate":
			return pick([
				"%s detonated on purpose. The coroner needs a mop and a cigarette." % n,
				"%s went out like a propane saint. Closed casket, open bar." % n,
				"Self-destructed, as a treat. %s, you beautiful maniac." % n,
			])
		"zoo_lunch":
			return pick([
				"Nature is metal at the Memphis Zoo. %s just put a tourist on the lunch menu." % n,
				"%s let the exhibits hunt. The gift shop is going to need a new slogan." % n,
				"The zoo called. They want %s's recipe. It's mostly screaming." % n,
			])
		"abduction":
			return pick([
				"%s beamed someone up. The mothership is already warming the probe." % n,
				"%s hit the abduction beam like a booty call from orbit." % n,
				"Say hello to the mothership for us, courtesy of %s. Pants optional." % n,
			])
		_:
			return ""


## Dec 5 text pass: toasts are one short line — players glance, not read.
static func stage_up(stage: int) -> String:
	var bag := RunDefs.cash_carry_cap(stage)
	if stage >= 2 and stage <= 8:
		return "Stage %d — %s · bag %d" % [stage, RunDefs.stage_name(stage), bag]
	return "Stage %d — %s" % [stage, RunDefs.stage_name(stage)]


static func form_locked(form_key: String, stage_need: int) -> String:
	return "%s unlocks at Stage %d" % [FormDefs.display(form_key), stage_need]


static func became(form_key: String) -> String:
	if form_key == FormDefs.PYRAMID:
		return pick(["You're the Pyramid now.", "You're the building now."])
	if form_key == FormDefs.HUMAN:
		return pick(["Blend in. Walk normal.", "You're wearing a person."])
	if form_key == FormDefs.ALTIMA:
		return pick(["Rusty Altima. No fear.", "2009 Altima. Check engine on."])
	if form_key == FormDefs.CHARGER:
		return pick(["Charger. Temp tags.", "Loud Charger. Bad ideas."])
	if form_key == FormDefs.MATA_BUS:
		return pick(["MATA bus. Late and loud.", "Public transit, baby."])
	if form_key == FormDefs.BBQ_SMOKER:
		return pick(["Smoker. Park by houses.", "BBQ smoker. Go cook."])
	if form_key == FormDefs.TRUCK:
		return pick(["Truck. Vaults go in the bed.", "Big truck energy."])
	if form_key == FormDefs.KAREN:
		return pick(["Karen. Ask for the manager.", "White SUV. No chill."])
	return "You're a %s." % FormDefs.display(form_key)


static func popped_out() -> String:
	return pick(["Back to alien.", "The worm is back."])


static func ate_human() -> String:
	return pick(["Ate a human.", "Snack time."])


static func picked_up(_tier: int, _type_key: String = "") -> String:
	return pick(["Yoink!", "Cha-ching."])


static func stole(thief: String, loot: String, victim: String, i_was_robbed: bool) -> String:
	if i_was_robbed:
		return "%s stole your %s!" % [thief, loot]
	return "Stole %s's %s!" % [victim, loot]


static func claimed_loot(loot: String) -> String:
	return "Claimed the %s." % loot


static func combined(tier: int) -> String:
	return "Combined into a %s." % FormDefs.tier_display(tier)


static func deposited(amount: int) -> String:
	return pick(["+%d to the Pyramid" % amount, "Fed the Pyramid +%d" % amount])


static func atm_burst() -> String:
	return pick(["ATM busted!", "ATM down. Bags everywhere."])


static func house_claimed() -> String:
	return "Safe house claimed."


static func house_unclaimed() -> String:
	return "Safe house released."


static func robbed_house(owner: String, i_am_victim: bool) -> String:
	if i_am_victim:
		return "%s robbed your Big House!" % owner
	return "Robbed %s's Big House!" % owner


static func big_house_upgraded() -> String:
	return "Big House!"


static func need_vaults(cost: int) -> String:
	var s := "s" if cost != 1 else ""
	return "Big House needs %d Vault%s." % [cost, s]


static func bbq_sold() -> String:
	return pick(["BBQ sold — cash dropped.", "Ribs sold. Stack acquired."])


static func park_to_cook() -> String:
	return "Park by a house to cook."


static func pothole_hit(vehicle: String) -> String:
	return "Your pothole got a %s!" % vehicle


static func truck_wrecked(vehicle: String) -> String:
	return "Truck wrecked a %s!" % vehicle


static func smoke_cloud() -> String:
	return "Smoke cloud!"


static func overdrive() -> String:
	return "Overdrive! Deposits 2×."


static func new_run() -> String:
	return "New run. Power the Pyramid."


static func heading_autopilot() -> String:
	return "Autopilot to the Pyramid."


static func blast_broke(loot: String) -> String:
	return "Blast broke a %s open!" % loot
