class_name GameVersion
extends RefCounted
## Semantic versions for the installed build vs GitHub release tags.
## Accepts "v0.1.7", "0.1.8", "0.1.8-dev", and treats a missing patch as 0.

const DEV_VERSION := "dev"


static func installed() -> String:
	var raw := str(ProjectSettings.get_setting("application/config/version", DEV_VERSION)).strip_edges()
	if raw == "":
		return DEV_VERSION
	return raw


static func normalize(raw: String) -> String:
	var s := raw.strip_edges()
	if s.begins_with("v") or s.begins_with("V"):
		s = s.substr(1)
	return s


static func parse(raw: String) -> Array:
	## Returns [major, minor, patch] or an empty array when the string is not a version.
	var s := normalize(raw)
	if s == "" or s.to_lower() == DEV_VERSION:
		return []
	var core := s.split("-", true, 1)[0].split("+", true, 1)[0]
	var parts := core.split(".")
	if parts.is_empty() or parts.size() > 3:
		return []
	var out: Array = [0, 0, 0]
	for i in parts.size():
		if not str(parts[i]).is_valid_int():
			return []
		out[i] = int(parts[i])
		if out[i] < 0:
			return []
	return out


static func compare(a: String, b: String) -> int:
	## -1 if a < b, 0 if equal, 1 if a > b. Unparseable values sort before real versions.
	var pa := parse(a)
	var pb := parse(b)
	if pa.is_empty() and pb.is_empty():
		return 0
	if pa.is_empty():
		return -1
	if pb.is_empty():
		return 1
	for i in 3:
		if int(pa[i]) < int(pb[i]):
			return -1
		if int(pa[i]) > int(pb[i]):
			return 1
	return 0


static func is_newer(remote: String, local: String) -> bool:
	return compare(remote, local) > 0


static func is_dev(raw: String) -> bool:
	return parse(raw).is_empty()
