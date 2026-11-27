import Foundation

extension AdventureSession {
    static func mill() -> AdventureSession {
        AdventureSession(
            title: "The Mill",
            place: Place(name: "The mill house", note: "ground floor, dusk"),
            vitals: Vitals(health: 18, healthMax: 24, stamina: 11, staminaMax: 20),
            inventory: [
                Item(id: "lantern", name: "Lantern", detail: "Cracked glass, wick recently trimmed.", note: "lit"),
                Item(id: "key", name: "Iron key", detail: "Cold, and cut for a lock you have not found.", note: nil),
                Item(id: "map", name: "Torn map", detail: "A road, a wheel, and a river that ends in a tear.", note: nil)
            ],
            turns: [
                Turn(kind: .player, text: "The mill door sticks, then gives. I step inside."),
                Turn(kind: .narrator, text: "Flour hangs in the air like weather. The last of the day comes through a broken shutter and lies on the stones. Somewhere above, wood ticks as it cools."),
                Turn(kind: .player, text: "I light the lantern and set it on the table."),
                Turn(kind: .narrator, text: "The wick takes. The dark steps back a pace and stays there. Your shadow joins you on the wall, taller than it ought to be."),
                Turn(
                    kind: .narrator,
                    text: "The wheel outside the window has stopped. The stream still moves, dark as iron, worrying the paddles without turning them. The key in your pocket is cold. The map in your coat has lost the river.",
                    plate: "mill-dusk"
                )
            ]
        )
    }
}

/// Local stand-in for the tale engine. The shell talks to a `Narrator`;
/// this one keeps The Mill playable until a model is wired in.
struct SampleNarrator: Narrator {
    func respond(to input: String, session: AdventureSession) async -> AdventureSession {
        do {
            try await Task.sleep(for: .milliseconds(520))
        } catch {
            return session
        }
        return Self.reply(to: input, session: session)
    }

    static func reply(to raw: String, session: AdventureSession) -> AdventureSession {
        var session = session
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = line.lowercased()

        func setLantern(_ note: String?) {
            guard let index = session.inventory.firstIndex(where: { $0.id == "lantern" }) else { return }
            session.inventory[index].note = note
        }

        let here = session.place.name
        let lanternLit = session.inventory.first { $0.id == "lantern" }?.note == "lit"

        func say(_ text: String, plate: String? = nil) {
            var turn = Turn(kind: .narrator, text: text, plate: plate)
            if plate == nil, session.place.name == here, let previous = session.current {
                turn.plate = previous.plate
                turn.plateData = previous.plateData
            }
            session.turns.append(turn)
        }

        if q == "help" || q == "?" {
            say("Look around. Examine what you carry. Climb the stair, step outside, or rest.")
            return session
        }

        if contains(q, any: ["rest", "wait", "sit", "breathe"]) {
            session.vitals.stamina += 4
            session.vitals.health += 1
            session.vitals = session.vitals.clamped()
            say("You sit. The building ticks around you. A little strength comes back into your legs.")
            return session
        }

        if contains(q, any: ["inventory", "pack", "carrying", "what do i have", "what am i carrying"]) {
            let names = session.inventory.map { item in
                item.note.map { "\($0) \(item.name.lowercased())" } ?? item.name.lowercased()
            }
            say(names.isEmpty ? "You are carrying nothing." : "You are carrying \(listed(names)).")
            return session
        }

        if contains(q, any: ["extinguish", "put out", "douse", "blow out"]) {
            guard lanternLit else {
                say("The lantern is already dark.")
                return session
            }
            setLantern("dark")
            say("You pinch the wick. The mill becomes mostly sound: water, timber, your own breath.")
            return session
        }

        if contains(q, any: ["light", "relight"]) && q.contains("lantern") {
            guard !lanternLit else {
                say("The lantern is already burning, steady as a held breath.")
                return session
            }
            setLantern("lit")
            say("The wick takes again. The room comes back in a small circle.")
            return session
        }

        if mentionsItem(q, "lantern") {
            say(lanternLit
                ? "The glass is cracked along one pane. The flame leans when you breathe. Someone trimmed this wick not long ago."
                : "The lantern is cold. A stub of wick waits under the cracked glass.")
            return session
        }

        if mentionsItem(q, "key") {
            say("Iron, cut for a lock larger than anything in this room. No stamp. It takes the lantern light and does not give it back.")
            return session
        }

        if mentionsItem(q, "map") {
            say("Soft at the folds. A road, a wheel drawn like a flower, and a river that ends in a clean tear, as if the water were lifted out.")
            return session
        }

        if contains(q, any: ["jump", "leap"]) {
            guard session.vitals.health > 1 else {
                say("You stay where you are. You are too hurt to throw yourself at the floor.")
                return session
            }
            session.vitals.health -= 1
            session.vitals.stamina -= 3
            session.vitals = session.vitals.clamped()
            say("You jump a gap in the boards and meet them badly. The lantern gutters, then steadies.")
            return session
        }

        if contains(q, any: ["stair", "climb", "upstairs", "loft", "ascend"]) || q == "up" || q.hasPrefix("go up") {
            guard here != "The loft" else {
                say("You are already among the gears. The axle does not care.")
                return session
            }
            guard here == "The mill house" else {
                say("The stair is inside the mill. The path only leads back to the door.")
                return session
            }
            guard session.vitals.stamina > 0 else {
                say("Your legs refuse the stair. Rest, then try again.")
                return session
            }
            session.vitals.stamina -= 3
            session.vitals = session.vitals.clamped()
            session.place = Place(name: "The loft", note: "among the gears")
            say("The stair complains at every step. The loft is gears and the smell of old grain. The axle comes through the wall and stops, bolted, waiting.")
            return session
        }

        if q == "down" || q.hasPrefix("go down") || contains(q, any: ["descend", "downstairs"]) {
            guard here == "The loft" else {
                say("You are already on the ground.")
                return session
            }
            session.place = Place(name: "The mill house", note: "ground floor, dusk")
            say("You take the stair down. The lantern is where you left it. The dark has stayed in its corner.", plate: "mill-dusk")
            return session
        }

        if contains(q, any: ["outside", "towpath", "leave", "exit"]) || q == "out" || q == "path" {
            if here == "The loft" {
                say("The door is below you. The loft has only the stair.")
                return session
            }
            if here == "The towpath" {
                say("You are already on the path. The wheel hangs over the water and does not turn.")
                return session
            }
            session.place = Place(name: "The towpath", note: "along the stream")
            say("You step onto the path. The wheel hangs over the water, mossed and still. Night is not here, but it has sent word.")
            return session
        }

        if contains(q, any: ["look", "where", "around", "examine room", "describe"]) {
            switch here {
            case "The loft":
                say("Dust on the gears. A brake lever, thrown and cold. From here the wheel is only an axle and a promise. The stair goes back down.")
            case "The towpath":
                say("The stream is dark and quick. Behind you the mill door is a warmer rectangle. Nothing else on the path is moving.")
            default:
                say("Stone underfoot, timber overhead. Two sacks have split and given up their flour. A stair climbs into the dark. The door still stands open on the path.", plate: "mill-dusk")
            }
            return session
        }

        if contains(q, any: ["take", "get", "pick up", "grab"]) {
            say("Nothing here asks to be carried. What you have is enough.")
            return session
        }

        say("Nothing in the mill answers to that. You can look, examine what you carry, climb, step outside, or rest.")
        return session
    }

    private static func contains(_ text: String, any words: [String]) -> Bool {
        words.contains { text.contains($0) }
    }

    private static func mentionsItem(_ text: String, _ item: String) -> Bool {
        guard text.contains(item) else { return false }
        if contains(text, any: ["examine", "inspect", "study", "read", "look at", "look"]) {
            return true
        }
        return text == item || text == "the \(item)" || text == "x \(item)"
    }

    private static func listed(_ names: [String]) -> String {
        switch names.count {
        case 0: return "nothing"
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default:
            let head = names.dropLast().joined(separator: ", ")
            return "\(head), and \(names.last ?? "")"
        }
    }
}
