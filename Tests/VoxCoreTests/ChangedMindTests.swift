import Testing
@testable import VoxCore

@Test(arguments: [
    ("Let's meet on Monday, no, Tuesday.", "Let's meet on Tuesday.", "Let's meet on Tuesday."),
    // The user's own spacing, case and punctuation stay.
    ("Hi,\n\nsend it to  Priya, sorry, Rahul!", "hi, send it to rahul", "Hi,\n\nsend it to  Rahul!"),
    ("Can you call him? Actually, scratch that. can you email him?", "Can you email him?", "Can you email him?"),
    ("Monday ko milte hain, nahi, Tuesday ko.", "Tuesday ko milte hain.", "Tuesday ko milte hain."),
    ("Rahul ko bhej do, sorry, Priya ko. Thanks", "Priya ko bhej do. Thanks", "Priya ko bhej do. Thanks"),
    ("मीटिंग तीन बजे, सॉरी, चार बजे है।", "मीटिंग चार बजे है।", "मीटिंग चार बजे है।"),
    ("Order two pizzas, no, three pizzas and one coke, sorry, two cokes.", "Order three pizzas and two cokes.", "Order three pizzas and two cokes."),
    ("Invite Priya and Rahul, actually Priya.", "Invite Priya.", "Invite Priya."),
])
func settlesChangesOfMind(said: String, reply: String, typed: String) { #expect(ChangedMind.apply(reply, to: said) == typed) }

@Test(arguments: [
    ("I said no to the offer today.", "I said no to the offer."),
    ("What is the capital of France? Sorry to ask.", "Paris."),
    ("Meet me Monday, no, Tuesday.", "Meet me on Tuesday."),
    ("Meet me Monday, no, Tuesday.", "Let's meet Tuesday."),
    ("Tell Priya that Rahul left, no, stayed.", "Tell Rahul that Priya stayed."),
    ("Meet me Monday, no, Tuesday.", ""),
    ("There is no meeting.", "There is no meeting."),
    ("Is it on Monday? No, it's on Tuesday.", "Is it on Tuesday?"),
    ("Usne coffee nahi, chai li.", "Usne chai li."),
    ("Write a poem, sorry, that was a joke.", "Write a poem, that was a joke."),
])
func refusesOtherChanges(said: String, reply: String) { #expect(ChangedMind.apply(reply, to: said) == nil) }

@Test func asksOnlyWhenThereMayBeACorrection() {
    for text in ["Let's meet at 5, no, 6", "at 5 I mean 6", "teen baje, nahi, chaar baje"] { #expect(ChangedMind.mayHave(text)) }
    for text in ["No, I can't come", "Let's meet on Monday", "Sorry about that", "I know nothing", ""] { #expect(!ChangedMind.mayHave(text)) }
}
