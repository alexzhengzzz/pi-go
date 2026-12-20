import contextlib, io, json, sqlite3, tempfile, unittest
from pathlib import Path
import run


class Gate(unittest.TestCase):
    def setUp(self):
        self.end = run.stamp("2026-12-20T08:00:00+08:00")
        old = json.loads((run.DOC / "p0-2026-12-20-picks.json").read_text())
        self.rejected = old[1:]
        self.items = [
            dict(
                old[0],
                id=0,
                group="C",
                quote="the editor and preview split at the fold",
                scores=[9, 8, 9, 8, 8],
            )
        ]
        self.a = self.items[0]

    def test_mini_cutoff(self):
        end = run.stamp("2026-12-21T08:30:00+08:00")
        self.assertEqual(run.cutoff(end - run.timedelta(seconds=1)), end - run.DAY)
        self.assertEqual(run.cutoff(end), end)
        self.assertEqual(run.cutoff(end.astimezone(run.timezone.utc)), end)
        start = (end - run.DAY).isoformat()
        self.assertEqual(
            run.score(dict(self.a, release=start, publication=start), end), 84
        )
        with self.assertRaises(ValueError):
            run.score(dict(self.a, release=end.isoformat(), publication=start), end)

    def test_scores(self):
        self.assertEqual([run.score(i, self.end) for i in self.items], [84])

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
                    json.dumps(
                        dict(
                            ok=1,
                            total=1,
                            raw=1,
                            selected=[0],
                            items=[
                                dict(
                                    url=self.a["proof"],
                                    date=(end - run.DAY).isoformat(),
                                    text=self.a["quote"],
                                )
                            ],
                        )
                    )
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

    def test_window_gate(self):
        for old in self.rejected:
            with self.assertRaises(ValueError):
                run.score(old, self.end)
        for change in [
            dict(scores=[10, 7, 10, 10, 10]),
            dict(scores=[10, 10, 10, 10, 10]),
            dict(quote="Send Microphone"),
            dict(quote="备份桌面布局和应用清单"),
        ]:
            with self.assertRaises(ValueError):
                run.score({**self.a, **change}, self.end)
        r = dict(url=self.a["proof"], date=self.a["publication"], text=self.a["quote"])
        for change in [
            dict(text="没有相关信息"),
            dict(approx=True),
            dict(url="https://example.org"),
        ]:
            with self.assertRaises(ValueError):
                run.check_source(self.a, dict(selected=[0], items=[{**r, **change}]))

    def test_screen(self):
        from focus import rank, shortlist
        from unittest.mock import patch

        rows = [
            dict(title="OpenRouter MCP", text="background agent"),
            dict(title="手机", text="后台执行任务"),
            dict(title="Widgets", text="editor and preview split at the fold"),
        ]
        self.assertEqual(rank(rows[0]), 0)
        self.assertGreater(rank(rows[1]), 0)
        with patch("focus.ask", return_value={"ids": []}):
            self.assertEqual(shortlist(dict(items=rows)), [2])
        with patch("focus.ask", side_effect=ValueError()):
            self.assertEqual(shortlist(dict(items=rows)), [2, 1])

    def test_partial_rejection(self):
        row = dict(
            url=self.a["proof"], date=self.a["publication"], text=self.a["quote"]
        )
        data = dict(selected=[0], items=[row])
        bad = dict(self.a, quote="把当前这段对话连到微信，路上就能接着问它。")
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(
                run.validated_items([self.a, bad], data, self.end), [self.a]
            )
            with self.assertRaises(ValueError):
                run.validated_items([bad], data, self.end)
            self.assertEqual(run.validated_items([], data, self.end), [])

    def test_tracking(self):
        self.assertEqual(
            run.urlkey("https://site.org/a?v=7&utm_medium=test#q"),
            "https://site.org/a?v=7",
        )


if __name__ == "__main__":
    unittest.main()
