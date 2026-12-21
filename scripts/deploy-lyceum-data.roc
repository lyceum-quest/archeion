app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.23.0/GNN5tt2gKdX4dhawg4915C4YB193woHFdcCkz31fhGxv.tar.zst" }

import cli.Cmd
import cli.Env
import cli.OsStr
import cli.Path
import cli.Sleep
import cli.Stderr
import cli.Stdout
import LyceumWebsite

data = "/var/lib/lyceum/data"

# The content pair by default; `lexica` installs the dictionary and morphology pair built by build-lsj and build-morph.
content = ["texts.db", "editions.db"]

lexica = ["lsj.db", "morph.db"]

lock = "/var/lib/lyceum/data/.aristos-deploy-lock"

main! = |args| {
	# Staging is reached over the tailnet; the hosts and URLs come from .env.example settings.
	(name, set) = match args.map(OsStr.display) {
		[n] => (n, "content")
		[n, s] => (n, s)
		_ => ("", "")
	}
	files = match set {
		"content" => Ok(content)
		"lexica" => Ok(lexica)
		_ => Err(Deploy("Usage: deploy-lyceum-data staging|production [lexica]"))
	}?
	target = match name {
		"staging" => LyceumWebsite.staging(setting!(LyceumWebsite.staging_host), setting!(LyceumWebsite.staging_url))
		"production" => {
			_ = require((Env.var_str!("LYCEUM_DEPLOY_PRODUCTION") ?? "") == "1", "Production requires LYCEUM_DEPLOY_PRODUCTION=1")?
			LyceumWebsite.production(setting!(LyceumWebsite.production_host), setting!(LyceumWebsite.production_url))
		}
		_ => Err(Deploy("Usage: deploy-lyceum-data staging|production [lexica]"))
	}?
	host = target.host
	url = target.url
	source = "${website_dir!({})?}/data"
	# Validate the complete pair before even acquiring the remote lock.
	_ = local_check!(source, files)?
	expected = hashes(run!("sha256sum", paths(source, files))?)
	_ = remote!(host, ["mkdir", "--mode=700", "--", lock])?
	result = deploy_locked!(host, url, source, files, expected)
	unlock = remote!(host, ["rmdir", "--", lock])
	match (result, unlock) {
		(Ok(_), Ok(_)) => Stdout.line!("Deployed ${Str.join_with(files, " and ")} to ${host} (${url}/)")
		(Err(problem), Ok(_)) => Err(problem)
		(_, Err(problem)) => {
			Stderr.line!("Lock cleanup failed: ${lock}; deployment result: ${Str.inspect(result)}") ?? {}
			Err(problem)
		}
	}
}

paths = |dir, files| files.map(|file| "${dir}/${file}")

quote = |arg| "'${Str.replace_each(arg, "'", "'\\''")}'"

hashes = |output| Str.split_on(Str.trim(output), "\n").map(|line| List.first(Str.split_on(line, " ")) ?? "")

require = |condition, message| if condition Ok({}) else Err(Deploy(message))

run! = |program, args| {
	output = Cmd.new_str(program).args_str(args).exec_output!() ? |err| Deploy(Str.inspect(err))
	Ok(Str.trim(output.stdout_utf8))
}

# SSH joins arguments into a remote command string: quote every word, not only paths.
remote! = |host, args| run!("ssh", ["-o", "BatchMode=yes", "-o", "ConnectTimeout=15", host, Str.join_with(args.map(quote), " ")])

local_check! = |source, remaining| match remaining {
	[] => Ok({})
	[file, .. as rest] => {
		path = "${source}/${file}"
		_ = run!("test", ["-f", path])?
		_ = local_sidecars!(path, ["-wal", "-shm", "-journal"])?
		checked = run!("sqlite3", ["-readonly", "-bail", path, "PRAGMA integrity_check; PRAGMA journal_mode;"])?
		_ = require(List.contains(["ok\ndelete", "ok\ntruncate", "ok\npersist"], checked), "Unsafe SQLite database ${path}: ${checked}")?
		local_check!(source, rest)
	}
}

local_sidecars! = |path, suffixes| match suffixes {
	[] => Ok({})
	[suffix, .. as rest] => {
		_ = run!("test", ["!", "-e", "${path}${suffix}"])?
		local_sidecars!(path, rest)
	}
}

remote_clean! = |host, remaining| match remaining {
	[] => Ok({})
	[file, .. as rest] => {
		_ = remote!(host, ["test", "!", "-e", "${data}/${file}-wal"])?
		_ = remote!(host, ["test", "!", "-e", "${data}/${file}-shm"])?
		_ = remote!(host, ["test", "!", "-e", "${data}/${file}-journal"])?
		remote_clean!(host, rest)
	}
}

verify! = |host, dir, files, expected| {
	actual = hashes(remote!(host, List.prepend(paths(dir, files), "sha256sum"))?)
	require(actual == expected, "SHA256 mismatch in ${dir}")
}

# Production ran an admin panel beside the reader until the Lyceum website removed it; a host not yet redeployed
# still has the unit. Manage whichever units the host has installed; an installed unit must still be active.
units! = |host| match remote!(host, ["systemctl", "cat", "--quiet", "lyceum-admin.service"]) {
	Ok(_) => ["lyceum", "lyceum-admin"]
	Err(_) => ["lyceum"]
}

services! = |host, action| remote!(host, List.concat(["systemctl", action], units!(host)))

active! = |host, names| match names {
	[] => Ok({})
	[name, .. as rest] => {
		_ = remote!(host, ["systemctl", "is-active", "--quiet", name])?
		active!(host, rest)
	}
}

deploy_locked! = |host, url, source, files, expected| {
	baseline = hashes(remote!(host, List.prepend(paths(data, files), "sha256sum"))?)
	stage = remote!(host, ["mktemp", "-d", "${data}/.aristos-deploy.XXXXXXXXXX"])?
	# mktemp's output is used by scp as well as SSH: constrain it to this template.
	_ = require(Str.starts_with(stage, "${data}/.aristos-deploy.") and List.all(Str.to_utf8(stage), |byte| (byte >= 97 and byte <= 122) or (byte >= 65 and byte <= 90) or (byte >= 48 and byte <= 57) or List.contains([47, 46, 45], byte)), "Unexpected remote staging path")?
	incoming = "${stage}/incoming"
	backup = "${stage}/backup"
	_ = remote!(host, ["mkdir", "--mode=700", "--", incoming, backup])?
	_ = Stdout.line!("Retained deployment directory: ${stage}; backup pair: ${backup}")?
	_ = run!("scp", List.concat(List.prepend(paths(source, files), "-B"), ["${host}:${incoming}/"]))?
	_ = verify!(host, incoming, files, expected)?
	_ = local_check!(source, files)?
	_ = require(hashes(run!("sha256sum", paths(source, files))?) == expected, "Local databases changed during staging")?

	# Any failure from stop onward may mean services are stopped, even if SSH failed.
	match prepare!(host, backup, files, baseline) {
		Err(problem) => {
			recovery = start_healthy!(host, url)
			Stderr.line!("Deployment aborted before install; restart result: ${Str.inspect(recovery)}; retained ${backup}") ?? {}
			Err(problem)
		}
		Ok(_) => match install!(host, url, incoming, files, expected) {
			Ok(_) => {
				match prune!(host) {
					Ok(_) => {}
					Err(problem) => Stderr.line!("Deployed, but old deployment directories were not removed: ${Str.inspect(problem)}") ?? {}
				}
				Ok({})
			}
			Err(problem) => {
				match rollback!(host, url, backup, files, baseline) {
					Ok(_) => Stderr.line!("Previous database pair restored; backups retained: ${backup}") ?? {}
					Err(recovery) => {
						stopped = services!(host, "stop")
						Stderr.line!("ROLLBACK FAILED: ${Str.inspect(recovery)}; stop result: ${Str.inspect(stopped)}. Do not restart until repaired; backups: ${backup}") ?? {}
					}
				}
				Err(problem)
			}
		}
	}
}

prepare! = |host, backup, files, baseline| {
	_ = services!(host, "stop")?
	_ = remote_clean!(host, files)?
	_ = verify!(host, data, files, baseline)?
	_ = remote!(host, List.concat(["cp", "--preserve=all", "--reflink=auto", "--"], List.append(paths(data, files), backup)))?
	verify!(host, backup, files, baseline)
}

install! = |host, url, incoming, files, expected| {
	_ = remote!(host, List.concat(["install", "-o", "lyceum", "-g", "lyceum", "-m", "0644", "--"], List.append(paths(incoming, files), data)))?
	_ = verify!(host, data, files, expected)?
	_ = start_healthy!(host, url)?
	verify!(host, data, files, expected)
}

# Every deploy retains its directory (the incoming pair and the pair it replaced, over 3 GB). After a deploy succeeds,
# all but the newest keep_deploys are removed, so the data disk does not fill: on 2026-12-02 nine filled staging's
# 40 GB, and a deploy failed halfway.
keep_deploys = 2

prune! = |host| {
	listing = remote!(host, ["find", data, "-maxdepth", "1", "-type", "d", "-name", ".aristos-deploy.*", "-printf", "%T@ %p\\n"])?
	for dir in stale_deploys(listing, keep_deploys) {
		_ = remote!(host, ["rm", "-rf", "--", dir])?
	}
	Ok({})
}

# The deployment directories in `find -printf "%T@ %p"` output beyond the newest `keep`, oldest last. A path not made
# by mktemp's template here is never returned.
stale_deploys = |listing, keep| {
	dirs = List.keep_oks(
		Str.split_on(Str.trim(listing), "\n"),
		|line| match Str.split_first(line, " ") {
			Ok({ before, after }) => {
				seconds = U64.from_str(List.first(Str.split_on(before, ".")) ?? "") ?? 0
				if deploy_dir(after) Ok({ seconds, dir: after }) else Err(NotADeployDir)
			}
			Err(_) => Err(NotADeployDir)
		},
	)
	List.sort_with(dirs, |a, b| if a.seconds > b.seconds Before else if a.seconds < b.seconds After else Same) |> List.drop_first(keep) |> List.map(|d| d.dir)
}

deploy_dir = |path| {
	name = Str.drop_prefix(path, "${data}/.aristos-deploy.")
	name != path and name != "" and List.all(Str.to_utf8(name), |byte| (byte >= 97 and byte <= 122) or (byte >= 65 and byte <= 90) or (byte >= 48 and byte <= 57))
}

expect stale_deploys("100.5 /var/lib/lyceum/data/.aristos-deploy.aaa\n300.1 /var/lib/lyceum/data/.aristos-deploy.ccc\n200.9 /var/lib/lyceum/data/.aristos-deploy.bbb", 2) == ["/var/lib/lyceum/data/.aristos-deploy.aaa"]

expect stale_deploys("1 /var/lib/lyceum/data/.aristos-deploy.a/..\n2 /tmp/x\n3 /var/lib/lyceum/data/.aristos-deploy.b", 0) == ["/var/lib/lyceum/data/.aristos-deploy.b"]

rollback! = |host, url, backup, files, baseline| {
	_ = services!(host, "stop")?
	# Never overwrite a live journal, including one unexpectedly created on restart.
	_ = remote_clean!(host, files)?
	_ = remote!(host, List.concat(["cp", "--preserve=all", "--"], List.append(paths(backup, files), data)))?
	_ = verify!(host, data, files, baseline)?
	_ = start_healthy!(host, url)?
	verify!(host, data, files, baseline)
}

start_healthy! = |host, url| {
	_ = services!(host, "start")?
	health!(host, url, 12)
}

health! = |host, url, attempts| {
	result = probe!(host, url)
	match result {
		Ok(_) => Ok({})
		Err(problem) => if attempts <= 1 {
			Err(problem)
		} else {
			Sleep.millis!(2000)
			health!(host, url, attempts - 1)
		}
	}
}

probe! = |host, url| {
	_ = active!(host, units!(host))?
	_ = remote!(host, ["curl", "--fail", "--silent", "--show-error", "--max-time", "10", "--output", "/dev/null", "http://127.0.0.1:8080/health"])?
	_ = run!("curl", ["--fail", "--silent", "--show-error", "--max-time", "15", "--output", "/dev/null", "${url}/health"])?
	Ok({})
}

setting! = |key| LyceumWebsite.setting(key, Env.var_str!(OsStr.from_str(key)) ?? "", Path.read_utf8!(Path.utf8(LyceumWebsite.dotenv_path)) ?? "")

website_dir! = |{}| {
	dir = LyceumWebsite.dir(setting!(LyceumWebsite.name))?
	if Path.is_dir!(Path.utf8(dir)) ?? Bool.False Ok(dir) else Err(Deploy("${LyceumWebsite.name}=${dir} is not a directory"))
}
