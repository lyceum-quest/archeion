import RawJson

# Requests to TypeSafe's Jev (POST `endpoint` with `Authorization: Bearer $TYPESAFE_API_KEY`), which answers closed
# multiple-choice questions with probabilities, and the answers read back. Pure: the CLI sends them.
Jev :: [].{

	endpoint : Str
	endpoint = "https://api.typesafe.ai/v1/systemone"

	model : Str
	model = "jev-1.13.0"

	# The body for a decision request `{ "state": any JSON, "questions": { name: question }, "model"?: str }`:
	# `state` defaults to `{}`, `model` to `model`.
	decide_body : Str -> Try(Str, Str)
	decide_body = |request| {
		found = RawJson.members(request) ? |problem| "the request is not a JSON object: ${problem}"
		questions = RawJson.get(found, "questions") ? |_| "the request has no \"questions\""
		if List.is_empty(RawJson.members(questions) ?? []) {
			return Err("\"questions\" must be an object of at least one named question")
		}
		chosen = RawJson.get(found, "model") ?? RawJson.string(model)
		state = RawJson.get(found, "state") ?? "{}"
		Ok(RawJson.object([("model", chosen), ("state", state), ("questions", questions)]))
	}

	# The answers of a Jev response, as `{ "answers": ..., "usage": ... }`.
	answers : Str -> Try(Str, Str)
	answers = |response| {
		found = RawJson.members(response) ? |_| "Jev's response is not a JSON object: ${response}"
		match RawJson.get(found, "answers") {
			Ok(answered) => Ok(RawJson.object([("answers", answered), ("usage", RawJson.get(found, "usage") ?? "null")]))
			Err(_) => Err("Jev's response has no answers: ${response}")
		}
	}

	# A learner's answer to grade: what they were asked about (`greek`, in `context`), reference translations or
	# glosses, and their answer.
	Answer : { kind : Str, greek : Str, context : Str, references : List(Str), answer : Str }

	# The decision request that grades `submitted`, from its JSON.
	grade_request : Str -> Try(Str, Str)
	grade_request = |submitted| {
		parsed : Try(Answer, _)
		parsed = Json.parse(submitted)
		given = parsed ? |_| "expected {\"kind\", \"greek\", \"context\", \"references\": [...], \"answer\"}, all strings but references"
		task = match given.kind {
			"meaning" => "The learner was asked what the Greek word `greek` means where it stands in `context`."
			"phrase" => "The learner was asked what the Greek phrase `greek` means where it stands in `context`."
			"translation" => "The learner was asked to translate the Greek `greek` (its sentence is `context`)."
			other => return Err("kind must be meaning, phrase or translation, not ${other}")
		}
		if Str.trim(given.greek) == "" or List.is_empty(given.references) {
			return Err("greek and at least one reference are required")
		}
		state = RawJson.object([
			("task", RawJson.string(task)),
			("greek", RawJson.string(given.greek)),
			("context", RawJson.string(given.context)),
			("references", "[${Str.join_with(List.map(given.references, RawJson.string), ",")}]"),
			("answer", RawJson.string(given.answer)),
		])
		question = RawJson.object([
			("type", RawJson.string("choice")),
			("instructions", RawJson.string(instructions)),
			("criteria", RawJson.object(List.map(criteria, |(option, description)| (option, RawJson.string(description))))),
		])
		Ok(RawJson.object([("model", RawJson.string(model)), ("state", state), ("questions", RawJson.object([("verdict", question)]))]))
	}

	# The verdict of a grading response: `{ "verdict", "confidence", "probabilities" }`.
	verdict : Str -> Try(Str, Str)
	verdict = |response| {
		found = RawJson.members(response) ? |_| "Jev's response is not a JSON object: ${response}"
		answered = RawJson.members(RawJson.get(found, "answers") ? |_| "Jev's response has no answers: ${response}") ? |problem| problem
		judged = RawJson.members(RawJson.get(answered, "verdict") ? |_| "Jev did not answer the verdict: ${response}") ? |problem| problem
		choice = RawJson.get(judged, "choice") ? |_| "Jev's verdict has no choice: ${response}"
		if !List.any(criteria, |(option, _)| RawJson.string(option) == choice) {
			return Err("Jev chose ${choice}, which is not an option")
		}
		Ok(
			RawJson.object([
				("verdict", choice),
				("confidence", RawJson.get(judged, "confidence") ?? "null"),
				("probabilities", RawJson.get(judged, "probabilities") ?? "null"),
			]),
		)
	}
}

instructions : Str
instructions = "Judge the learner's `answer` to `task` against the Greek, its `context` and the `references` (correct translations or glosses). Judge the meaning the answer conveys, not its wording: any English that says the same thing as a reference in this context is correct, however differently it is phrased, and the references are examples rather than the only right answers."

criteria : List((Str, Str))
criteria = [
	("correct", "The answer conveys the meaning of the Greek in this context, as the references do. Synonyms, a freer or more literal rendering, different word order or English construction, and small slips of English spelling or grammar that do not change the meaning are all correct."),
	("partly_correct", "The answer gets part of the meaning but misses or distorts something that matters: a sense that fits the word in general but not here, one wrong element among right ones, a wrong subject, object, person, number, tense, voice or mood that changes what is said, or a part of the Greek left out or added."),
	("incorrect", "The answer does not convey the meaning: a wrong sense, the meaning of a different word, mostly missing or unrelated, the opposite meaning, or no real attempt (blank, a guess with no relation to the Greek, or \"I don't know\")."),
]
