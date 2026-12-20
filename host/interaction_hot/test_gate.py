import contextlib, io, json, sqlite3, tempfile, unittest
from pathlib import Path
import run


class Gate(unittest.TestCase):
    def setUp(self):
        self.end = run.stamp("2026-12-20T08:00:00+08:00")
        self.items = json.loads((run.DOC / "edition-2026-12-20.json").read_text())
        self.a = self.items[0]

    def test_scores(self):
        self.assertEqual([run.score(i, self.end) for i in self.items], [84, 76])

    def test_cutoff(self):
        for t in ["2026-12-19T07:59:59+08:00", "2026-12-20T00:00:00Z", "2026-12-19"]:
            with self.assertRaises(ValueError):
                run.score(dict(self.a, release=t), self.end)
        self.assertEqual(
            run.score(dict(self.a, release="2026-12-19T00:00:00Z"), self.end), 84
        )

    def test_noise_and_proof(self):
        for bad in [
            dict(title="修复悬浮窗"),
            dict(title="Bug fixes"),
            dict(verified=False),
            dict(video="https://example.org/v"),
            dict(scores=[9, 9, 3, 9, 9]),
            dict(proof=""),
        ]:
            with self.assertRaises(ValueError):
                run.score({**self.a, **bad}, self.end)

    def test_video_evidence(self):
        import vision
        from unittest.mock import patch

        with (
            tempfile.TemporaryDirectory() as folder,
            patch.object(vision, "ROOT", Path(folder)),
        ):
            clip = json.loads((run.DOC / "video-review.json").read_text())[0]
            candidate = dict(
                self.a,
                video=clip["url"],
                timecode=clip["timecode"],
                reviewed=True,
                scene=clip["review"],
            )
            with self.assertRaises(ValueError):
                run.score(candidate, self.end)
            vision.record(clip["url"]).write_text(json.dumps(clip))
            self.assertEqual(run.score(candidate, self.end), 84)
            for change in [dict(timecode="00:00"), dict(reviewed=False)]:
                with self.assertRaises(ValueError):
                    run.score({**candidate, **change}, self.end)
            vision.record(clip["url"]).write_text(json.dumps(dict(clip, demo=False)))
            with self.assertRaises(ValueError):
                run.score(candidate, self.end)

    def test_reissue(self):
        old = run.HOME
        self.addCleanup(setattr, run, "HOME", old)
        with (
            tempfile.TemporaryDirectory() as path,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            run.HOME = Path(path)
            db = run.connect()
            for n in range(2):
                end = self.end + n * run.DAY
                (run.HOME / f"{end.date()}.json").write_text(
                    json.dumps(dict(ok=1, total=1, raw=1))
                )
                item = dict(
                    self.a,
                    publication=(end - run.DAY).isoformat(),
                    release=(end - run.DAY).isoformat(),
                )
                if n:
                    with self.assertRaises(sqlite3.IntegrityError):
                        run.publish(db, end, [item])
                    self.assertFalse((run.HOME / f"{end.date()}.md").exists())
                else:
                    run.publish(db, end, [item])
            db.close()

    def test_tracking(self):
        self.assertEqual(
            run.urlkey("https://site.org/a?v=7&utm_medium=test#q"),
            "https://site.org/a?v=7",
        )


if __name__ == "__main__":
    unittest.main()
