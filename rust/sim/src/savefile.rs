//! Writing the save file without destroying what was there. Builds share one path, so the file on
//! disk may be one that this build cannot read, or can only read in part.

use std::fs::{self, File};
use std::io::{self, Write as _};
use std::path::{Path, PathBuf};

use crate::save;

/// Writes `text` to `path` through a temporary file, so `path` always holds a whole save.
///
/// The file replaced is kept as `<path>.bak` if this build would write it back unchanged. Anything
/// else (cut off, another version, fields this build would drop) is first kept as
/// `<path>.kept-N`, which is never written over. The backup is then kept that way too, because the
/// next save replaces it. Nothing is written to `path` if either copy fails.
///
/// A backup is also kept that way before the next save could be the last to replace it: a co-op
/// (V3) backup behind a solo save, as a build from before co-op leaves when it writes over
/// `camp.ron`, and any backup with no `path` beside it.
///
/// A symlinked save is written where it points, and a read-only one is left alone.
pub fn write(path: &Path, text: &str) -> io::Result<()> {
    let target = follow(path)?;
    // Renaming over a file ignores its permissions, so ask first.
    if fs::metadata(&target).is_ok_and(|m| m.permissions().readonly()) {
        return Err(io::ErrorKind::PermissionDenied.into());
    }
    match fs::read(path) {
        Ok(old) if is_own(&old) => {
            // A co-op backup about to be replaced by a solo save is the last of P2.
            match fs::read(beside(path, "bak")) {
                Ok(backup) if backup.starts_with(b"V3(") && !old.starts_with(b"V3(") => {
                    keep(path, &backup)?;
                }
                Ok(_) => {}
                Err(e) if e.kind() == io::ErrorKind::NotFound => {}
                Err(e) => return Err(e),
            }
            replace(&beside(path, "bak"), &old)?;
        }
        Ok(old) => {
            keep(path, &old)?;
            match fs::read(beside(path, "bak")) {
                Ok(backup) => keep(path, &backup)?,
                Err(e) if e.kind() == io::ErrorKind::NotFound => {}
                Err(e) => return Err(e),
            }
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => match fs::read(beside(path, "bak")) {
            Ok(backup) => keep(path, &backup)?,
            Err(e) if e.kind() == io::ErrorKind::NotFound => {}
            Err(e) => return Err(e),
        },
        Err(e) => return Err(e),
    }
    replace(&target, text.as_bytes())
}

/// The file `path` leads to, which need not exist. Renaming onto a link would replace the link.
fn follow(path: &Path) -> io::Result<PathBuf> {
    let mut at = path.to_path_buf();
    for _ in 0..8 {
        if !fs::symlink_metadata(&at).is_ok_and(|m| m.is_symlink()) {
            return Ok(at);
        }
        // A relative link starts from the directory the link is in; `join` keeps an absolute one.
        let to = fs::read_link(&at)?;
        at = at.parent().unwrap_or(Path::new("")).join(to);
    }
    Err(io::Error::other("too many levels of symbolic links"))
}

/// True if loading `bytes` and saving again loses nothing.
fn is_own(bytes: &[u8]) -> bool {
    std::str::from_utf8(bytes).is_ok_and(|text| {
        save::from_str(text)
            .and_then(|sim| save::to_string(&sim))
            .is_ok_and(|again| again == text)
    })
}

fn beside(path: &Path, suffix: &str) -> PathBuf {
    let mut name = path.as_os_str().to_owned();
    name.push(".");
    name.push(suffix);
    name.into()
}

fn keep(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let mut n = 1u32;
    loop {
        let copy = beside(path, &format!("kept-{n}"));
        match fs::read(&copy) {
            Ok(there) if there == bytes => return Ok(()),
            Ok(_) => n += 1,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return replace(&copy, bytes),
            Err(e) => return Err(e),
        }
    }
}

fn replace(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let tmp = beside(path, &format!("tmp-{}", std::process::id()));
    let written = File::create(&tmp)
        .and_then(|mut f| {
            f.write_all(bytes)?;
            f.sync_all()
        })
        .and_then(|()| fs::rename(&tmp, path));
    if written.is_err() {
        // The error that matters is the one from writing.
        let _ = fs::remove_file(&tmp);
    }
    written
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{ActorKind, Sim};

    /// A directory of its own, removed when the test ends.
    struct Dir(PathBuf);

    impl Dir {
        fn new(name: &str) -> Self {
            let dir = std::env::temp_dir()
                .join(format!("dotterel-savefile-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&dir);
            fs::create_dir(&dir).unwrap();
            Self(dir)
        }

        fn files(&self) -> Vec<String> {
            let mut names: Vec<String> = fs::read_dir(&self.0)
                .unwrap()
                .map(|e| e.unwrap().file_name().into_string().unwrap())
                .collect();
            names.sort();
            names
        }

        fn read(&self, name: &str) -> Vec<u8> {
            fs::read(self.0.join(name)).unwrap()
        }
    }

    impl Drop for Dir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn text(warmth: f32) -> String {
        let mut sim = Sim::default();
        sim.players[0].warmth = warmth;
        sim.spawn(ActorKind::Player);
        save::to_string(&sim).unwrap()
    }

    #[test]
    fn keeps_the_previous_save_as_a_backup() {
        let dir = Dir::new("backup");
        let path = dir.0.join("camp.ron");
        for warmth in [10.0, 20.0, 30.0] {
            write(&path, &text(warmth)).unwrap();
        }
        assert_eq!(dir.files(), ["camp.ron", "camp.ron.bak"]);
        assert_eq!(dir.read("camp.ron"), text(30.0).as_bytes());
        assert_eq!(dir.read("camp.ron.bak"), text(20.0).as_bytes());
    }

    #[test]
    fn keeps_what_it_cannot_write_back() {
        let dir = Dir::new("kept");
        let path = dir.0.join("camp.ron");
        write(&path, &text(10.0)).unwrap();
        write(&path, &text(20.0)).unwrap();
        let cut = &text(30.0).into_bytes()[..40];
        let unknown_field = text(40.0).replacen("V2((", "V2((\n    later: 7,", 1);
        assert!(save::from_str(&unknown_field).is_ok());
        let others: [&[u8]; 4] = [cut, b"V9(())", unknown_field.as_bytes(), &[0xff, 0xfe]];
        for other in others {
            fs::write(&path, other).unwrap();
            write(&path, &text(50.0)).unwrap();
        }
        // The good backup is not traded for a file that does not load.
        assert_eq!(dir.read("camp.ron.bak"), text(10.0).as_bytes());
        assert_eq!(dir.read("camp.ron.kept-2"), text(10.0).as_bytes());
        for (other, n) in others.iter().zip([1, 3, 4, 5]) {
            assert_eq!(dir.read(&format!("camp.ron.kept-{n}")), *other);
        }
        // The same file again needs no second copy.
        fs::write(&path, cut).unwrap();
        write(&path, &text(50.0)).unwrap();
        assert_eq!(dir.files().len(), 7, "{:?}", dir.files());
    }

    #[test]
    fn saving_twice_after_a_cut_off_file_keeps_the_backup() {
        let dir = Dir::new("twice");
        let path = dir.0.join("camp.ron");
        write(&path, &text(10.0)).unwrap();
        write(&path, &text(20.0)).unwrap();
        let cut = &text(30.0).into_bytes()[..40];
        fs::write(&path, cut).unwrap();
        write(&path, &text(40.0)).unwrap();
        write(&path, &text(50.0)).unwrap();
        assert_eq!(dir.read("camp.ron.kept-1"), cut);
        assert_eq!(dir.read("camp.ron.kept-2"), text(10.0).as_bytes());
        assert_eq!(dir.read("camp.ron.bak"), text(40.0).as_bytes());
    }

    #[test]
    fn a_failed_write_leaves_the_save_alone() {
        let dir = Dir::new("failed");
        let path = dir.0.join("camp.ron");
        fs::write(&path, "V9(())").unwrap();
        // A directory where the temporary file goes makes every write fail.
        for name in ["camp.ron.kept-1", "camp.ron"] {
            let tmp = beside(&dir.0.join(name), &format!("tmp-{}", std::process::id()));
            fs::create_dir(&tmp).unwrap();
            assert!(write(&path, &text(10.0)).is_err(), "{name}");
            assert_eq!(dir.read("camp.ron"), b"V9(())");
            fs::remove_dir(&tmp).unwrap();
        }
    }

    /// A build from before #50 writes over `camp.ron` and leaves `.bak` as the only co-op copy.
    #[test]
    fn a_co_op_backup_is_not_traded_for_a_solo_save() {
        let coop = include_str!("../fixtures/saves/coop-v3.ron");
        let dir = Dir::new("coop-backup");
        let path = dir.0.join("camp.ron");
        fs::write(beside(&path, "bak"), coop).unwrap();
        fs::write(&path, text(10.0)).unwrap();
        write(&path, &text(20.0)).unwrap();
        let kept = dir.files().iter().any(|f| dir.read(f) == coop.as_bytes());
        assert!(kept, "{:?}", dir.files());
    }

    #[test]
    fn a_backup_without_a_save_outlives_two_saves() {
        let dir = Dir::new("orphan-backup");
        let path = dir.0.join("camp.ron");
        fs::write(beside(&path, "bak"), text(10.0)).unwrap();
        write(&path, &text(20.0)).unwrap();
        write(&path, &text(30.0)).unwrap();
        let old = text(10.0).into_bytes();
        let kept = dir.files().iter().any(|f| dir.read(f) == old);
        assert!(kept, "{:?}", dir.files());
    }

    /// Neither gap may add a copy per save, or a second one for the same file.
    #[test]
    fn repeating_either_gap_keeps_one_copy() {
        let coop = include_str!("../fixtures/saves/coop-v3.ron");
        let dir = Dir::new("bounded");
        let path = dir.0.join("camp.ron");
        for round in 0..3 {
            fs::write(beside(&path, "bak"), coop).unwrap();
            fs::write(&path, text(10.0)).unwrap();
            for n in 0..20 {
                write(&path, &text(20.0 + n as f32)).unwrap();
            }
            fs::write(beside(&path, "bak"), coop).unwrap();
            fs::remove_file(&path).unwrap();
            for n in 0..20 {
                write(&path, &text(20.0 + n as f32)).unwrap();
            }
            assert_eq!(
                dir.files(),
                ["camp.ron", "camp.ron.bak", "camp.ron.kept-1"],
                "round {round}"
            );
        }
    }

    /// A backup that cannot be read may be the co-op one, so it is not renamed over.
    #[cfg(unix)]
    #[test]
    fn an_unreadable_backup_is_not_replaced() {
        use std::os::unix::fs::PermissionsExt as _;
        let coop = include_str!("../fixtures/saves/coop-v3.ron");
        let dir = Dir::new("unreadable-backup");
        let path = dir.0.join("camp.ron");
        let bak = beside(&path, "bak");
        fs::write(&bak, coop).unwrap();
        fs::write(&path, text(10.0)).unwrap();
        fs::set_permissions(&bak, fs::Permissions::from_mode(0o0)).unwrap();
        // Root reads it anyway, and then keeps it like any other.
        let readable = fs::read(&bak).is_ok();
        let saved = write(&path, &text(20.0));
        assert_eq!(saved.is_ok(), readable, "{saved:?}");
        if !readable {
            assert_eq!(dir.read("camp.ron"), text(10.0).as_bytes());
            fs::set_permissions(&bak, fs::Permissions::from_mode(0o644)).unwrap();
            assert_eq!(dir.read("camp.ron.bak"), coop.as_bytes());
        }
    }

    #[cfg(unix)]
    #[test]
    fn a_symlinked_save_stays_a_link() {
        let dir = Dir::new("link");
        fs::create_dir(dir.0.join("elsewhere")).unwrap();
        let target = dir.0.join("elsewhere/camp.ron");
        let path = dir.0.join("camp.ron");
        fs::write(&target, text(10.0)).unwrap();
        std::os::unix::fs::symlink("elsewhere/camp.ron", &path).unwrap();
        write(&path, &text(20.0)).unwrap();
        assert!(fs::symlink_metadata(&path).unwrap().is_symlink());
        assert_eq!(fs::read(&target).unwrap(), text(20.0).as_bytes());
        assert_eq!(dir.read("camp.ron.bak"), text(10.0).as_bytes());
    }

    #[test]
    fn a_read_only_save_is_not_replaced() {
        let dir = Dir::new("readonly");
        let path = dir.0.join("camp.ron");
        fs::write(&path, text(10.0)).unwrap();
        let mut permissions = fs::metadata(&path).unwrap().permissions();
        permissions.set_readonly(true);
        fs::set_permissions(&path, permissions).unwrap();
        assert!(write(&path, &text(20.0)).is_err());
        assert_eq!(dir.read("camp.ron"), text(10.0).as_bytes());
        assert_eq!(dir.files(), ["camp.ron"]);
    }

    /// Two saves in a row over each file this build cannot write back: the second must not undo
    /// what the first kept.
    #[test]
    fn a_co_op_save_follows_the_backup_rules() {
        let coop = include_str!("../fixtures/saves/coop-v3.ron");
        let cut = &coop[..coop.len() / 2];
        let unknown = coop.replacen("actor: 3,", "actor: 3,\n            later: 7,", 1);
        assert!(save::from_str(&unknown).is_ok());
        let unmatched = coop.replace("actor: 3,", "actor: 9,");
        for (name, bad) in [
            ("cut", cut),
            ("unknown", &unknown),
            ("unmatched", &unmatched),
        ] {
            let dir = Dir::new(&format!("coop-{name}"));
            let path = dir.0.join("camp.ron");
            write(&path, &text(10.0)).unwrap();
            write(&path, coop).unwrap();
            fs::write(&path, bad).unwrap();
            write(&path, coop).unwrap();
            write(&path, coop).unwrap();
            assert_eq!(dir.read("camp.ron.kept-1"), bad.as_bytes(), "{name}");
            assert_eq!(dir.read("camp.ron.kept-2"), text(10.0).as_bytes(), "{name}");
            assert_eq!(dir.read("camp.ron.bak"), coop.as_bytes(), "{name}");
            assert_eq!(dir.files().len(), 4, "{name}: {:?}", dir.files());
        }
    }

    /// Written by each build's own code: `main` before and after #27, the head of each Stage 2
    /// pull request, and the combined Stage 2 build.
    const WRITTEN_BY: [(&str, &str); 7] = [
        (
            "main aed4b56",
            include_str!("../fixtures/saves/main-aed4b56.ron"),
        ),
        (
            "main 998635a",
            include_str!("../fixtures/saves/main-998635a.ron"),
        ),
        (
            "#26 a209f74",
            include_str!("../fixtures/saves/pr26-a209f74.ron"),
        ),
        (
            "#28 e15439c",
            include_str!("../fixtures/saves/pr28-e15439c.ron"),
        ),
        (
            "#29 4ef2288",
            include_str!("../fixtures/saves/pr29-4ef2288.ron"),
        ),
        (
            "#30 7ee249d",
            include_str!("../fixtures/saves/pr30-7ee249d.ron"),
        ),
        (
            "stage2 03c5f3c",
            include_str!("../fixtures/saves/stage2-03c5f3c.ron"),
        ),
    ];

    #[test]
    fn saves_from_other_builds_load() {
        for (build, text) in WRITTEN_BY {
            let sim = save::from_str(text).unwrap_or_else(|e| panic!("{build}: {e}"));
            assert_eq!(sim.clock.seconds, 32500, "{build}");
            assert_eq!(sim.player_position(), [1.5, 0.5, -3.25], "{build}");
            assert_eq!(sim.fires.len(), 1, "{build}");
            assert!(sim.taken.contains(&3), "{build}");
        }
    }

    /// Written by `main` 86cd52a, villagers in: a quest under way, two flags, a fire and a bag.
    #[test]
    fn a_save_from_main_with_a_quest_under_way_loads_and_is_written_back_unchanged() {
        let text = include_str!("../fixtures/saves/main-86cd52a.ron");
        let sim = save::from_str(text).unwrap();
        assert_eq!(sim.journal.quests["cold_hearth"].stage, "road");
        assert!(sim.journal.flags.contains("knows_far_bank"));
        assert!(sim.journal.flags.contains("refused_reeve"));
        assert_eq!((sim.fires.len(), sim.loot.len()), (1, 1));
        assert!((1..=6).all(|id| sim.taken.contains(&id)));
        assert_eq!(save::to_string(&sim).unwrap().trim_end(), text.trim_end());
    }

    #[test]
    fn saving_over_any_of_them_keeps_it() {
        for (i, (build, text)) in WRITTEN_BY.into_iter().enumerate() {
            let dir = Dir::new(&format!("over-{i}"));
            let path = dir.0.join("camp.ron");
            fs::write(&path, text).unwrap();
            let mine = save::to_string(&save::from_str(text).unwrap()).unwrap();
            write(&path, &mine).unwrap();
            write(&path, &mine).unwrap();
            let kept = dir.files().iter().any(|f| dir.read(f) == text.as_bytes());
            assert!(kept || mine == text, "{build}: {:?}", dir.files());
        }
    }

    /// A save with quest and journal progress in the format `main` writes today (f5fdd79) is not
    /// another build's, so saving over it keeps only the backup.
    #[test]
    fn a_save_with_quest_progress_is_its_own() {
        let text = include_str!("../fixtures/saves/main-f5fdd79.ron");
        assert!(text.contains("cold_hearth") && text.contains("tracked: Some"));
        let dir = Dir::new("quests");
        let path = dir.0.join("camp.ron");
        fs::write(&path, text).unwrap();
        write(&path, text).unwrap();
        assert_eq!(dir.files(), ["camp.ron", "camp.ron.bak"]);
    }

    #[test]
    fn a_cut_off_file_and_an_unknown_version_are_refused_and_kept() {
        for (name, bytes) in [
            ("cut", include_str!("../fixtures/saves/cut-off.ron")),
            (
                "version",
                include_str!("../fixtures/saves/unknown-version.ron"),
            ),
        ] {
            assert!(save::from_str(bytes).is_err(), "{name}");
            let dir = Dir::new(name);
            let path = dir.0.join("camp.ron");
            fs::write(&path, bytes).unwrap();
            write(&path, &text(10.0)).unwrap();
            write(&path, &text(20.0)).unwrap();
            assert_eq!(dir.read("camp.ron.kept-1"), bytes.as_bytes(), "{name}");
        }
    }
}
