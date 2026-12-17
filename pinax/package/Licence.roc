# The licences pinax accepts. Everything pinax publishes must be free to use, commercially too, so a licence is
# accepted only if it allows that; adding one here is a decision about what the apps may show (see
# docs/plans/pinax/README.md). `attribution`: show `credit`; `share_alike`: adaptations of the item keep its licence;
# `caveat`: a record under it must explain, in `caveat`, why the item is free (PD-Art); `media`: images may carry it
# (`facts` describes cited facts, never an image).
Licence :: [].{

	Entry : { id : Str, name : Str, url : Str, attribution : Bool, share_alike : Bool, caveat : Bool, media : Bool }

	allowed : List(Entry)
	allowed = [
		{ id: "CC0-1.0", name: "CC0 1.0", url: "https://creativecommons.org/publicdomain/zero/1.0/", attribution: Bool.False, share_alike: Bool.False, caveat: Bool.False, media: Bool.True },
		{ id: "PD", name: "Public domain", url: "https://creativecommons.org/publicdomain/mark/1.0/", attribution: Bool.False, share_alike: Bool.False, caveat: Bool.False, media: Bool.True },
		{ id: "PD-Art", name: "Public domain (faithful reproduction of a public-domain work)", url: "https://commons.wikimedia.org/wiki/Commons:Reuse_of_PD-Art_photographs", attribution: Bool.False, share_alike: Bool.False, caveat: Bool.True, media: Bool.True },
		{ id: "CC-BY-3.0", name: "CC BY 3.0", url: "https://creativecommons.org/licenses/by/3.0/", attribution: Bool.True, share_alike: Bool.False, caveat: Bool.False, media: Bool.True },
		{ id: "CC-BY-4.0", name: "CC BY 4.0", url: "https://creativecommons.org/licenses/by/4.0/", attribution: Bool.True, share_alike: Bool.False, caveat: Bool.False, media: Bool.True },
		{ id: "CC-BY-SA-3.0", name: "CC BY-SA 3.0", url: "https://creativecommons.org/licenses/by-sa/3.0/", attribution: Bool.True, share_alike: Bool.True, caveat: Bool.False, media: Bool.True },
		{ id: "CC-BY-SA-4.0", name: "CC BY-SA 4.0", url: "https://creativecommons.org/licenses/by-sa/4.0/", attribution: Bool.True, share_alike: Bool.True, caveat: Bool.False, media: Bool.True },
		{ id: "facts", name: "Facts cited from a reference, not copied", url: "", attribution: Bool.False, share_alike: Bool.False, caveat: Bool.False, media: Bool.False },
	]

	# Licences that come up and are refused, with the reason.
	refused : List((Str, Str))
	refused = [
		("CC-BY-NC-4.0", "non-commercial only"),
		("CC-BY-NC-SA-4.0", "non-commercial only"),
		("CC-BY-NC-ND-4.0", "non-commercial only, no derivatives"),
		("CC-BY-ND-4.0", "no derivatives"),
		("all-rights-reserved", "not licensed for reuse"),
	]

	# The accepted licence `id`, or why it is not accepted.
	find : Str -> Try(Entry, Str)
	find = |id|
		match List.find_first(allowed, |entry| entry.id == id) {
			Ok(entry) => Ok(entry)
			Err(_) =>
				match List.find_first(refused, |(name, _)| name == id) {
					Ok((_, reason)) => Err("licence ${id} is refused: ${reason}")
					Err(_) => Err("licence ${id} is not in the allowed list (pinax/package/Licence.roc)")
				}
			}
}
