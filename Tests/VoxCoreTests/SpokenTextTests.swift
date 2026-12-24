import Testing
@testable import VoxCore

@Test(arguments: [
    ("Um, so I think, uh, we should go.", "So I think, we should go."),
    ("We can meet on Monday, umm.", "We can meet on Monday."),
    ("Ahh I forgot the uh the file", "I forgot the file"),
    ("I I want to go to the the office", "I want to go to the office"),
    ("I want to, I want to go home.", "I want to go home."),
    ("We need the report report by Friday", "We need the report by Friday"),
    ("The the plan is ready.", "The plan is ready."),
    ("Hi Priya,\n\numm the draft is ready", "Hi Priya,\n\nthe draft is ready"),
    ("First line um\nsecond line", "First line\nsecond line"),
    ("Umm main main kal aaunga", "Main kal aaunga"),
    ("kal meeting hai, hmm, aur aur budget bhi dekhna hai", "kal meeting hai, aur budget bhi dekhna hai"),
    ("उम्म, मैं मैं कल आऊंगा।", "मैं कल आऊंगा।"),
    ("अ, LinkedIn खोलना।", "LinkedIn खोलना।"),
    ("நான் நான் நாளைக்கு வரேன்", "நான் நாளைக்கு வரேன்"),
    ("It works, uh, right?", "It works, right?"),
    ("Aam, let's meet on Monday with you.", "Let's meet on Monday with you."),
    ("Is it done, um?", "Is it done?"),
])
func cleansDictation(said: String, typed: String) { #expect(SpokenText.clean(said) == typed) }

@Test(arguments: [
    "", "  ", "Hmm.", "Umm", "dheere dheere chalo", "Sab alag alag files mein kya kya hai?", "धीरे धीरे चलो", "घर घर जाओ", "மெல்ல மெல்ல நட",
    "It was very very good, bye bye.", "I know that that is true, and he had had enough.", "My number is 98 98 10 10", "Call nine nine one one for me",
    "do do rupaye do", "No. No. I will not.", "We won. We won.", "Thank you, thank you!", "I love Duran Duran", "Take me to the ER", "A 100 Ah battery",
    "Uh-huh, I agree", "uh-oh", "The word \"um\" is a filler", "5 mm wide", "  keep   my  spaces\n", "Hum saath saath hain", "अ से अनार", "He went to UM", "( a ) b", "Aam, kela aur santra lao",
])
func keepsWhatWasMeant(text: String) { #expect(SpokenText.clean(text) == text) }
