import Foundation

enum UnpitchedNotationFixtures {
    static func score(body: String, timewise: Bool, lines: Int = 5, clef: String = "<sign>G</sign><line>2</line>") -> String {
        let contents = """
        <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>1</staves><clef>\(clef)</clef><staff-details><staff-lines>\(lines)</staff-lines></staff-details></attributes>
        <direction><direction-type><words>Original solo-piano study: knock the piano case. Cross heads specify unpitched rhythmic actions, not keyed pitch or generated motion.</words></direction-type></direction>
        \(body)
        """
        let measures = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(contents)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(contents)</measure></part>"
        let root = timewise ? "score-timewise" : "score-partwise"
        return """
        <?xml version="1.0" encoding="UTF-8"?><\(root) version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>\(measures)</\(root)>
        """
    }

    static func pure(timewise: Bool, hidden: Bool = false) -> String {
        let visible = hidden ? " print-object=\"no\"" : ""
        let note = "<note color=\"#FF0000\"\(visible)><unpitched/><duration>1</duration><voice>1</voice><type>quarter</type><stem>up</stem><notehead>x</notehead><staff>1</staff></note>"
        return score(body: note + note, timewise: timewise)
    }
}

extension UnpitchedNotationFixtures {
    static func components(timewise: Bool, accidental: Bool = true) -> String {
        let sign = accidental ? "<accidental color=\"#FF0000\" parentheses=\"yes\">sharp</accidental>" : ""
        let body = """
        <note color="#0000FF"><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
        <note color="#FF0000"><unpitched><display-step>D</display-step><display-octave>5</display-octave></unpitched><duration>3</duration><voice>1</voice><type>eighth</type><dot color="#FF0000"/>\(sign)<stem>up</stem><notehead>x</notehead><beam number="1">begin</beam><notations><technical><open-string placement="above" color="#FF0000"/></technical></notations></note>
        <note color="#FF0000"><unpitched><display-step>E</display-step><display-octave>5</display-octave></unpitched><duration>1</duration><voice>1</voice><type>16th</type><stem>up</stem><notehead>x</notehead><beam number="1">end</beam></note>
        <note color="#0000FF"><pitch><step>F</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
        """
        return score(body: body, timewise: timewise)
            .replacingOccurrences(of: "<divisions>1</divisions>", with: "<divisions>4</divisions>")
            .replacingOccurrences(of: "<beats>2</beats>", with: "<beats>3</beats>")
    }
}

extension UnpitchedNotationFixtures {
    static func document(_ measures: [String], timewise: Bool) -> String {
        let content = measures.enumerated().map { index, value in
            timewise ? "<measure number=\"\(index + 1)\"><part id=\"P1\">\(value)</part></measure>"
                : "<measure number=\"\(index + 1)\">\(value)</measure>"
        }.joined()
        let body = timewise ? content : "<part id=\"P1\">\(content)</part>"
        let root = timewise ? "score-timewise" : "score-partwise"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
    }

    static func repeated(timewise: Bool, hidden: Bool = false) -> String {
        let printObject = hidden ? " print-object=\"no\"" : ""
        let first = """
        <attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef><staff-details number="1"><staff-lines>5</staff-lines></staff-details><staff-details number="2"><staff-lines>5</staff-lines></staff-details></attributes>
        <direction><direction-type><words>Original piano study: keyed notes in blue; red crosses indicate case knocks without definite pitch.</words></direction-type></direction>
        <note color="#0000FF"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <note color="#FF0000"\(printObject)><grace slash="yes"/><unpitched/><voice>2</voice><type>eighth</type><stem>up</stem><notehead>x</notehead><staff>2</staff></note>
        <note color="#FF0000"\(printObject)><unpitched><display-step>D</display-step><display-octave>5</display-octave></unpitched><duration>1</duration><voice>2</voice><type>quarter</type><stem>down</stem><notehead>x</notehead><staff>2</staff></note>
        <note color="#FF0000"\(printObject)><chord/><unpitched><display-step>E</display-step><display-octave>5</display-octave></unpitched><duration>1</duration><voice>2</voice><type>quarter</type><stem>down</stem><notehead>diamond</notehead><staff>2</staff></note>
        <note color="#FF0000"\(printObject)><cue/><unpitched/><duration>1</duration><voice>1</voice><type>quarter</type><notehead>circle-x</notehead><staff>1</staff></note>
        """
        let second = """
        <attributes><clef number="2"><sign>percussion</sign></clef><staff-details number="2"><staff-lines>1</staff-lines><staff-size scaling="100">75</staff-size></staff-details></attributes>
        <note color="#FF0000"\(printObject)><unpitched/><duration>1</duration><voice>2</voice><type>quarter</type><stem>up</stem><notehead>x</notehead><staff>2</staff></note>
        <note color="#0000FF"><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <note><rest/><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <barline location="right"><repeat direction="backward"/></barline>
        """
        return document([first, second], timewise: timewise)
    }
}
