"""离线回归测试，不请求行情。"""

import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np
import pandas as pd

from backtest import Replay
from engine import (
    check_cloud_open_fill,
    compute_daily_float_mv_yi,
    compute_protective_stop,
    prepare_states,
)
from regime import exposure, leadership, screen, v8_exposure
from selection import Universe, bucket


class StrategyTests(unittest.TestCase):
    def test_float_cap(self):
        df = pd.DataFrame({"raw_close": [10, 12, 8], "float_shares": [0, -100000, 0]})
        result = compute_daily_float_mv_yi(df)
        self.assertTrue(np.isnan(result.iloc[0]))
        self.assertEqual(result.iloc[1:].tolist(), [120, 80])
        self.assertEqual(compute_daily_float_mv_yi(df.iloc[:2]).iloc[-1], 120)

    def test_first_bar_only(self):
        # V10: 严禁高开超上限(+4.2%)后向下砸穿接飞刀
        self.assertIsNone(check_cloud_open_fill((106, 109, 104, 106, 900), 100, False))
        # V10: 区间内 [-0.5%, +4.2%] 开盘按开盘价成交
        self.assertEqual(
            check_cloud_open_fill((101.5, 103, 101, 102.5, 900), 100, False), 101.5
        )
        # V10: 微幅低开(-1.5%)后首根15m拉起突破 -0.5%(99.5) 向上触发；低开低走不触发
        self.assertEqual(
            check_cloud_open_fill((98.5, 101.0, 98.4, 100.8, 900), 100, False), 99.5
        )
        self.assertIsNone(
            check_cloud_open_fill((98.5, 99.2, 97.8, 98.0, 900), 100, False)
        )
        self.assertIsNone(check_cloud_open_fill(None, 100, False))
        self.assertIsNone(check_cloud_open_fill((100, 101, 99, 100, 0), 100, False))
        self.assertIsNone(check_cloud_open_fill((97, 101, 97, 100, 10), 100, False))
        # Legacy V8 模式向后兼容
        self.assertEqual(
            check_cloud_open_fill((106, 109, 104, 106, 900), 100, False, legacy=True),
            104.5,
        )

    def test_protective_stop_ladder(self):
        p0, r0 = compute_protective_stop(100.0, 0.0, 101.0, False)
        self.assertEqual((p0, r0), (93.2, "盘中风险底线止损"))
        p1, r1 = compute_protective_stop(100.0, 2.0, 105.0, False)
        self.assertEqual((p1, r1), (100.6, "保本安全垫止盈"))
        p2, r2 = compute_protective_stop(100.0, 8.6, 109.0, False)
        self.assertEqual((p2, r2), (102.4, "利润垫保利止盈"))
        p3, r3 = compute_protective_stop(100.0, 14.2, 115.5, False)
        self.assertEqual((p3, r3), (104.2, "波段锁利止盈"))
        p4, r4 = compute_protective_stop(100.0, 21.0, 125.0, False)
        self.assertEqual((p4, r4), (round(125.0 * (1 - 0.082), 2), "移动止盈"))
        self.assertTrue(p0 < p1 < p2 < p3 < p4)

    def test_excess(self):
        df = pd.DataFrame(
            {
                "datetime": pd.bdate_range("2024-01-01", periods=100),
                "close": np.arange(100.0) + 100,
            }
        )
        df = df.assign(
            open=df.close,
            high=df.close + 1,
            low=df.close - 1,
            raw_close=df.close,
            vol=1e7,
            amount=df.close * 1e7,
            float_shares=1e5,
        )
        sh = df.assign(close=[100] * 90 + [108] * 10)
        for board, expected in [(("a", 3.0, 2.0, True), -5.0), (None, 0.0)]:
            _, read = prepare_states(df, lambda day, b=board: b, sh, "000001")
            s = read(99)
            self.assertAlmostEqual(s["rel_b10"], expected)
            self.assertFalse(s["board_rel_ok"])
        _, read = prepare_states(
            df, lambda day: None, df.assign(close=[100] * 90 + [90] * 10), "000001"
        )
        self.assertFalse(read(99)["board_rel_ok"])

    def test_quality_fail_closed(self):
        self.assertEqual(bucket({}, {}, None), "missing_15m")
        s = {
            "gate_all": True,
            "exh": False,
            "stag": False,
            "t_ma5": 0,
            "is_old_monster_box": False,
        }
        self.assertEqual(
            bucket(s, {}, {"late_sneak_days": 2, "intraday_pattern": "正常分时"}),
            "S3_warning",
        )

    def test_snapshots(self):
        with tempfile.TemporaryDirectory() as tmp, patch("selection.CACHE", Path(tmp)):
            dates = ["2024-01-01", "2024-01-02", "2024-01-03"]
            for day in dates[1:]:
                path = Path(tmp) / day
                path.mkdir()
                (path / "universe.json").write_text(
                    json.dumps({"000001": [0, day, {}]})
                )
            sh = pd.DataFrame({"datetime": pd.to_datetime(dates)})
            u = Universe(path, sh, dates)
            self.assertEqual(u.proxy_days, 1)
            self.assertEqual(u.info("000001", dates[1])[1], dates[1])
            self.assertEqual(u.info("000001", dates[2])[1], dates[2])
            with self.assertRaises(ValueError):
                Universe(path, sh, dates, True)

    def test_suspension_and_limit_sell(self):
        days = ["a", "b", "c", "d", "e"]
        signal = {
            "code": "000001",
            "name": "test",
            "regime": "顺风进攻",
            "weight": 0.2,
            "date": "a",
            "board": "A",
            "industries": ["PCB"],
            "sniper_rank": 90,
            "safety_idx": 80,
            "close": 100,
            "is_20cm": False,
            "is_dip_entry": False,
            "l_red": None,
        }
        replay = Replay(None, None, [signal])
        st = {
            "open": 100,
            "close": 100,
            "high": 100,
            "low": 100,
            "exh": False,
            "is_20cm": False,
        }
        replay.state = lambda code, d: None if d == "c" else st
        replay.first = lambda code, d: (90 if d == "d" else 100, 100, 100, 100, 100)
        with patch("backtest.evaluate_eod_exit", return_value="exit"):
            report = replay.run(days)
        self.assertEqual(report["trades"][0]["entry"], "b")
        self.assertEqual(report["trades"][0]["exit"], "e")
        self.assertEqual(report["equity"]["b"], report["equity"]["c"])
        self.assertEqual(report["execution"]["locked_sell"], 1)
        replay.state = lambda code, d: None if d == "b" else st
        self.assertEqual(replay.run(days)["open_positions"], [])

    def test_industry_dedup_and_holiday_guard(self):
        # 两只股票概念名不同(CPO vs 人形机器人)，但主营行业同为 PCB -> 双槽去重只允许买排名第1的一只
        days = ["2026-01-26", "2026-01-27", "2026-02-05"]
        s1 = {
            "code": "002938",
            "name": "A",
            "regime": "顺风进攻",
            "weight": 0.3,
            "date": "2026-01-26",
            "board": "CPO概念",
            "industries": ["元器件", "PCB"],
            "sniper_rank": 92,
            "safety_idx": 88,
            "close": 100,
            "is_20cm": False,
            "is_dip_entry": False,
            "l_red": None,
        }
        s2 = {
            **s1,
            "code": "300476",
            "name": "B",
            "board": "人形机器人",
            "sniper_rank": 88,
        }
        replay = Replay(None, None, [s1, s2])
        replay.state = lambda code, d: {
            "open": 100,
            "close": 100,
            "high": 101,
            "low": 99,
            "exh": False,
            "is_20cm": False,
            "cannot_sell_limit": False,
        }
        replay.first = lambda code, d: (100, 101, 99, 100, 500)
        with patch("backtest.evaluate_eod_exit", return_value=None):
            res = replay.run(days, slots=2)
        # 2026-01-27 与 2026-02-05 相隔 9 天(>=5天长假)且浮盈 < 1.5%，触发长假前弱势避险于节后首日卖出，且仅 1 只入场
        self.assertEqual(res["n"], 1)
        self.assertEqual(res["trades"][0]["code"], "002938")
        self.assertEqual(res["trades"][0]["reason"], "长假前弱势避险")


class WatchTests(unittest.TestCase):
    def test_recover_only_from_complete_matching_five_minute_bars(self):
        from datetime import timedelta
        from unittest.mock import Mock
        from feeds import TIMES, Period, minute_window

        days = ['2026-12-15', '2026-12-16', '2026-12-17', '2026-12-18', '2026-12-21']
        times = [pd.Timestamp(f'{d} {hm}') for d in days for hm in TIMES]
        five = pd.DataFrame(dict(
            datetime=[t - timedelta(minutes=m) for t in times for m in (10, 5, 0)],
            open=[10, 11, 12] * 80, high=[11, 14, 13] * 80, low=[9, 8, 10] * 80,
            close=[11, 12, 13] * 80, vol=[1, 2, 3] * 80))
        broken = five.iloc[2::3].copy()
        broken.iloc[-9, 0] = pd.Timestamp('2026-12-21 13:00')
        with tempfile.TemporaryDirectory() as tmp:
            item = (Path(tmp), 0, '300759', days[-1], 0, 5)
            client = Mock()
            client.get_stock_kline.side_effect = [broken, five.iloc[1:], broken, five]
            self.assertIsNone(minute_window(client, item, expected=days))
            bars = minute_window(client, item, expected=days)
            self.assertEqual(client.get_stock_kline.call_args.args[2], Period.MIN_5)
            self.assertEqual(bars.datetime.tolist(), times)
            self.assertEqual(bars.iloc[-1][['open', 'high', 'low', 'close', 'vol']].tolist(),
                             [10, 14, 8, 13, 6])
            pd.testing.assert_frame_equal(minute_window(client, item, expected=days), bars)

    def test_missing_minutes_do_not_complete_a_failed_market_scan(self):
        import watch
        from types import SimpleNamespace

        day = '2026-12-21'
        u = SimpleNamespace(path=None, dates=[day], codes=['300759'])
        stock = dict(code='300759', market=0)
        buckets = {group: [] for group in watch.MARKET_GROUPS}
        buckets['missing_15m'] = [stock]
        with patch.object(watch, 'UnifiedTdxClient'), patch.object(watch, 'diagnose', return_value=('missing_15m', stock)), \
                patch.object(watch, 'environment', return_value={day: dict(leaders=50)}), \
                patch.object(watch, 'select', return_value=buckets):
            for discovery in [True, False]:
                with self.assertRaisesRegex(RuntimeError, '15 分钟线'):
                    watch.report(u, ['sz300759'], discovery, {})
            buckets['excluded'] = [dict(code='002837', market=0)]
            row, = watch.report(u, ['sz300759'], True, {})['rows']
            self.assertEqual(row['group'], 'unavailable')
            self.assertIn('15 分钟线', row['reason'])

    def test_market_groups_and_chart_end_at_close(self):
        import watch
        from types import SimpleNamespace

        day = '2026-12-18'
        universe = SimpleNamespace(path=None, dates=[day], codes=['300759', '600256'])
        frame = pd.DataFrame(dict(datetime=pd.date_range(end=day, periods=30),
                                  open=10, high=12, low=9, close=11))
        stock = dict(market=0, code='300759', name='样本', date=day, score=82.5,
                     is_20cm=True, float_mv_yi=250, amt5_yi=11, days_u1=2,
                     dist120=-5, ind_rel10=1, close=11, ret=1.5, ma10=10.3)
        buckets = {group: [] for group in watch.MARKET_GROUPS}
        buckets['S1_actionable'].append(stock)
        env = {day: dict(leaders=50, feedback=0, breadth=0.5, leader_day=0)}
        with patch.object(watch, 'UnifiedTdxClient'), patch.object(watch, 'stock_frame', return_value=frame), \
                patch.object(watch, 'environment', return_value=env), patch.object(watch, 'select', return_value=buckets):
            result = watch.report(universe, [], True, {})
            self.assertEqual(result['candidates'], [])
            self.assertEqual(result['market']['scanned'], 2)
            row, = result['market']['entries']
            self.assertEqual(row['group'], 'S1_observe')
            self.assertEqual(len(row['bars']), 24)
            self.assertEqual(row['bars'][-1], [10, 12, 9, 11])
            self.assertEqual([c['passed'] for c in row['checks']], [False, False, True, True, True])
            buckets['S1_observe'].clear()
            self.assertEqual(watch.report(universe, [], True, {})['market'], {'scanned': 2, 'entries': []})
            self.assertNotIn('market', watch.report(universe, [], False, {}))


class PolicyTests(unittest.TestCase):
    def setUp(self):
        self.signal = {
            "float_mv_yi": 200,
            "amt5_yi": 10,
            "days_u1": 2,
            "dist120": -3,
            "g60": 30,
            "q_ratio": 2.5,
            "ind_rel10": 1.2,
            "score": 84.0,
            "sh_above_ma20": True,
            "is_20cm": False,
        }
        self.env = {"leaders": 50, "leader_day": 0.0, "feedback": 0.0, "breadth": 0.5}

    def test_screen_v10(self):
        self.assertEqual(screen(self.signal.copy(), self.env), "S1_actionable")
        s_bad = {**self.signal, "ind_rel10": -1.5, "is_20cm": True, "score": 80.0}
        self.assertEqual(screen(s_bad, self.env), "S1_observe")
        self.assertIn("所属主营行业弱于大盘", s_bad["reasons"])
        self.assertIn("双创标的趋势评分不足83", s_bad["reasons"])

    def test_budget_v10_and_v8(self):
        bull = exposure(self.signal, self.env)
        self.assertEqual((bull["regime"], bull["weight"]), ("顺风进攻", 0.30))
        defensive = exposure(self.signal, {**self.env, "breadth": 0.40})
        self.assertEqual((defensive["regime"], defensive["weight"]), ("震荡防守", 0.18))
        ice = exposure(
            {**self.signal, "sh_above_ma20": False}, {**self.env, "breadth": 0.25}
        )
        self.assertEqual((ice["regime"], ice["weight"]), ("冰点禁追", 0.0))
        # V8 对照预算保持不变
        normal_v8 = v8_exposure(self.signal, self.env)
        self.assertAlmostEqual(normal_v8["weight"] * (0.065 + 0.003), 0.015)

    def test_previous_leaders(self):
        close = pd.DataFrame(np.full((30, 10), 100.0))
        close.iloc[-3, 0] = 120
        close.iloc[-2, 0] = 108
        close.iloc[-2, 1] = 150
        amount = close * 0 + 1e9
        env = leadership(close, amount)
        self.assertAlmostEqual(env.leader_day.iloc[-2], -10)
        pd.testing.assert_frame_equal(
            env.iloc[:-1], leadership(close.iloc[:-1], amount.iloc[:-1])
        )


class ResearchTests(unittest.TestCase):
    def test_new_screen(self):
        from adaptation import research_screen

        s = {
            "float_mv_yi": 300,
            "amt5_yi": 12,
            "dist120": -1,
            "days_u1": 2,
            "q_ratio": 3,
            "g60": 20,
        }
        self.assertEqual(research_screen(s), "S1_actionable")
        self.assertEqual(s["weight"], 0.25)
        s["days_u1"] = 1
        self.assertEqual(research_screen(s), "S1_observe")
        self.assertEqual(s["weight"], 0)

    def test_half_exit_accounting(self):
        from research import validate

        days = list("abcde")
        sig = {
            "date": "a",
            "code": "000001",
            "name": "A",
            "board": "b",
            "sniper_rank": 80,
            "safety_idx": 80,
            "close": 100,
            "weight": 0.25,
            "regime": "test",
            "l_red": None,
            "is_dip_entry": False,
            "is_20cm": False,
        }
        replay = Replay(None, None, [sig])
        replay.state = lambda code, d: {
            "open": 90 if d == "e" else 100,
            "high": 110,
            "low": 88,
            "close": 100,
            "is_20cm": False,
            "exh": False,
            "cannot_sell_limit": False,
        }
        replay.first = lambda code, d: (95 if d == "e" else 100, 110, 88, 100, 500)
        with patch("backtest.evaluate_eod_exit", side_effect=[None, None, "exit"]):
            result = replay.run(days, harvest=True, legacy=True)
        validate(result, days)
        self.assertEqual(result["n"], 1)
        t = result["trades"][0]
        self.assertEqual(t["partial_date"], "c")
        self.assertEqual(t["exit"], "e")
        cost = 100 * 1.0025
        net = (cost * 1.065 + 95) * 0.997 / 2 / cost - 1
        self.assertAlmostEqual(t["capital_pnl"], net * 0.25)
        self.assertAlmostEqual(result["equity"]["e"], 1 + 0.25 * net, places=6)

    def test_rolling_reference_does_not_leak(self):
        from adaptation import cohorts

        rows = [
            {"date": day, "amt5_yi": i, "g60": i} for i, day in enumerate("abbc", 1)
        ]
        self.assertEqual(
            [s["typical_amount"] for s in cohorts(rows, list("abc"))], [1, 1, 2]
        )


if __name__ == "__main__":
    unittest.main()
