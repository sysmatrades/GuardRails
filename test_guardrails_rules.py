"""Risk-rule, one-pair exposure and breakeven flow tests."""

import time
import unittest
from unittest.mock import patch

from fastapi import HTTPException

import main


class FakeRequest:
    def __init__(self, payload=None, form=b""):
        self._payload = payload
        self._form = form

    async def json(self):
        return self._payload

    async def body(self):
        return self._form


def _position_report(symbol, ticket="7", side="BUY"):
    return (
        f"{symbol},{ticket},{side},0.10,5.00,1.08000,1.12000,1.10000,1.10000"
    )


class RiskRuleConstantsTests(unittest.TestCase):
    def test_fixed_risk_and_limits(self):
        self.assertEqual(main.CHALLENGE_RISK_PCT, 1.0)
        self.assertEqual(main.FUNDED_RISK_PCT, 0.5)
        self.assertEqual(main.risk_pct_for_phase("challenge"), 1.0)
        self.assertEqual(main.risk_pct_for_phase("funded"), 0.5)
        self.assertEqual(main.MAX_LOSSES_PER_DAY, 3)
        self.assertEqual(main.MAX_OPEN_POSITIONS, 3)

    def test_position_limit_uses_new_max(self):
        acc = main.AccountState(login="1")
        acc.last_report = {
            "positions": "|".join(
                _position_report("EURUSD", "1")
                for _ in range(3)
            )
        }
        # Three identical rows still count as three reported positions.
        self.assertTrue(main.is_at_position_limit(acc))

    def test_each_loss_reduces_live_position_slots(self):
        acc = main.AccountState(login="1")
        two = "|".join([
            _position_report("EURUSD", "1"),
            _position_report("GBPUSD", "2"),
        ])
        three = "|".join([
            _position_report("EURUSD", "1"),
            _position_report("GBPUSD", "2"),
            _position_report("XAUUSD", "3"),
        ])

        # 0 losses: three live slots, so two open is fine and three is capped.
        self.assertEqual(main.max_live_positions(acc), 3)
        acc.last_report = {"positions": two}
        self.assertFalse(main.is_at_position_limit(acc))
        acc.last_report = {"positions": three}
        self.assertTrue(main.is_at_position_limit(acc))

        # 1 loss: two live slots, so one open is fine and two caps new entries.
        acc.daily_loss_count = 1
        self.assertEqual(main.max_live_positions(acc), 2)
        acc.last_report = {"positions": _position_report("EURUSD", "1")}
        self.assertFalse(main.is_at_position_limit(acc))
        acc.last_report = {"positions": two}
        self.assertTrue(main.is_at_position_limit(acc))

        # 2 losses: one live slot left; empty can open one, one open caps more.
        acc.daily_loss_count = 2
        self.assertEqual(main.max_live_positions(acc), 1)
        acc.last_report = {"positions": ""}
        self.assertFalse(main.is_at_position_limit(acc))
        acc.last_report = {"positions": _position_report("EURUSD", "1")}
        self.assertTrue(main.is_at_position_limit(acc))

        # 3 losses: no live slots and trading is blocked for the day.
        acc.daily_loss_count = 3
        self.assertEqual(main.max_live_positions(acc), 0)
        acc.last_report = {"positions": ""}
        self.assertTrue(main.is_at_position_limit(acc))
        self.assertTrue(main.is_blocked(acc))

    def test_copy_feeds_and_pending_reserve_slots(self):
        acc = main.AccountState(login="1")
        pending = "GBPUSD,9,BUY_LIMIT,1.25000,1.24000,1.28250"
        acc.last_report = {
            "positions": "|".join([
                _position_report("EURUSD", "1"),
                _position_report("USDJPY", "2"),
            ]),
            "pending": pending,
        }
        # Two open positions + one pending order leave no free slot.
        self.assertTrue(main.is_at_position_limit(acc))
        acc.last_report = {"positions": _position_report("EURUSD", "1"), "pending": pending}
        self.assertFalse(main.is_at_position_limit(acc))
        acc.last_report = {
            "positions": _position_report("EURUSD", "1"),
            "copy_positions": "|".join([
                _position_report("EURUSD", "1"),
                _position_report("XAUUSD", "2", "SELL"),
            ]),
            "copy_pending": "GBPUSD,9,SELL_LIMIT,1.30000,1.31000,1.25000",
        }
        self.assertTrue(main.is_at_position_limit(acc))
        # cTrader copy feeds already include the bot's own positions; don't
        # double-count them and trip the limit with just two real entities.
        acc.last_report = {
            "positions": "|".join([
                _position_report("EURUSD", "1"),
                _position_report("USDJPY", "2"),
            ]),
            "copy_positions": "|".join([
                _position_report("EURUSD", "1"),
                _position_report("USDJPY", "2"),
                _position_report("XAUUSD", "3", "SELL"),
            ]),
        }
        self.assertTrue(main.is_at_position_limit(acc))
        acc.last_report = {
            "positions": "|".join([
                _position_report("EURUSD", "1"),
                _position_report("USDJPY", "2"),
            ]),
            "copy_positions": "|".join([
                _position_report("EURUSD", "1"),
                _position_report("USDJPY", "2"),
            ]),
        }
        self.assertFalse(main.is_at_position_limit(acc))


class InstrumentExposureTests(unittest.TestCase):
    def test_prefix_suffix_and_spaced_roots_match(self):
        self.assertTrue(main.same_instrument("EURUSD.m", ".m", "EURUSD", "0"))
        self.assertTrue(main.same_instrument("EURUSDm", ".m", "EURUSD", "0"))
        self.assertTrue(main.same_instrument("EURUSD", ".m", "EURUSD.m", ".m"))
        self.assertTrue(main.same_instrument("US100.cash", "0", "US100", "0"))
        self.assertTrue(main.same_instrument("US 100", "0", "US100", "0"))
        self.assertTrue(main.same_instrument("EUR/USD", "0", "eurusd", "0"))
        self.assertFalse(main.same_instrument("EURUSD", ".m", "GBPUSD", "0"))
        self.assertFalse(main.same_instrument("US100", "0", "US500", "0"))

    def test_exposure_detects_same_direction_positions_pending_and_copy_feeds(self):
        acc = main.AccountState(login="1", suffix=".m")
        acc.last_report = {"positions": _position_report("EURUSD.m")}
        self.assertTrue(main.symbol_has_exposure(acc, "EURUSD", "BUY"))
        self.assertTrue(main.symbol_has_exposure(acc, "EURUSD.m", "BUY"))
        self.assertTrue(main.symbol_has_exposure(acc, "EURUSD"))
        # One BUY and one SELL per pair: opposite direction remains available.
        self.assertFalse(main.symbol_has_exposure(acc, "EURUSD", "SELL"))
        self.assertFalse(main.symbol_has_exposure(acc, "GBPUSD", "BUY"))

        acc.last_report = {
            "pending": "GBPUSD.m,9,BUY_LIMIT,1.25000,1.24000,1.28250"
        }
        self.assertTrue(main.symbol_has_exposure(acc, "GBPUSD", "BUY"))
        self.assertFalse(main.symbol_has_exposure(acc, "GBPUSD", "SELL"))
        self.assertFalse(main.symbol_has_exposure(acc, "EURUSD", "BUY"))

        acc.last_report = {
            "copy_positions": _position_report("XAUUSD.m", "11", "SELL")
        }
        self.assertTrue(main.symbol_has_exposure(acc, "XAUUSD", "SELL"))
        self.assertFalse(main.symbol_has_exposure(acc, "XAUUSD", "BUY"))
        # Unknown side is treated conservatively (blocks).
        acc.last_report = {"positions": "EURUSD.m,1,,0.10,5.00"}
        self.assertTrue(main.symbol_has_exposure(acc, "EURUSD", "BUY"))

        acc.last_report = {}
        self.assertFalse(main.symbol_has_exposure(acc, "EURUSD", "BUY"))


class CopyPlanExposureTests(unittest.IsolatedAsyncioTestCase):
    def _accounts(self):
        master = main.AccountState(login="master", phase="challenge", suffix="0")
        slave = main.AccountState(
            login="slave", phase="funded", suffix="m",
            symbols=["EURUSD.m"],
        )
        return master, slave

    async def test_same_direction_copy_on_slave_is_skipped_even_with_suffix(self):
        master, slave = self._accounts()
        slave.last_report = {"positions": _position_report("EURUSD.m", side="BUY")}
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=[]):
            command, error = main._copy_plan(
                master, "slave", "market", "EURUSD", "BUY", 1.10, 1.09
            )
        self.assertIsNone(command)
        self.assertIn("one BUY per pair", error)
        self.assertIn("already has a BUY", error)

    async def test_opposite_direction_copy_is_allowed(self):
        master, slave = self._accounts()
        slave.last_report = {"positions": _position_report("EURUSD.m", side="BUY")}
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=[]):
            command, error = main._copy_plan(
                master, "slave", "market", "EURUSD", "SELL", 1.10, 1.11
            )
        self.assertEqual(error, "")
        self.assertIn("OPEN_MARKET SELL EURUSD.m", command)

    async def test_alias_exposure_blocks_same_direction_copy(self):
        master = main.AccountState(login="master", phase="challenge", suffix=".pro")
        slave = main.AccountState(
            login="slave", phase="funded", suffix="0",
            symbols=["GOLD"], symbol_aliases={"XAUUSD": "GOLD"},
        )
        slave.last_report = {"positions": _position_report("GOLD", side="BUY")}
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=[]):
            command, error = main._copy_plan(
                master, "slave", "market", "XAUUSD.pro", "BUY", 2000.0, 1990.0
            )
        self.assertIsNone(command)
        self.assertIn("one BUY per pair", error)
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=[]):
            command, error = main._copy_plan(
                master, "slave", "market", "XAUUSD.pro", "SELL", 2000.0, 2010.0
            )
        self.assertEqual(error, "")
        self.assertIn("OPEN_MARKET SELL GOLD", command)

    async def test_inflight_copy_only_blocks_same_direction(self):
        master, slave = self._accounts()
        slave.last_report = {}
        legs = [{
            "link_kind": "position", "status": "queued",
            "link_symbol": "EURUSD", "link_side": "BUY",
        }]
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=legs):
            command, error = main._copy_plan(
                master, "slave", "market", "EURUSD", "SELL", 1.10, 1.11
            )
            self.assertEqual(error, "")
            self.assertIn("OPEN_MARKET SELL EURUSD.m", command)
            blocked, blocked_error = main._copy_plan(
                master, "slave", "market", "EURUSD", "BUY", 1.10, 1.09
            )
        self.assertIsNone(blocked)
        self.assertIn("one BUY per pair", blocked_error)
        self.assertIn("copy queued", blocked_error)

    async def test_third_open_position_blocks_fourth_copy(self):
        master, slave = self._accounts()
        slave.last_report = {
            "positions": "|".join([
                _position_report("EURUSD.m", "1"),
                _position_report("GBPUSD.m", "2"),
                _position_report("USDJPY.m", "3"),
            ])
        }
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=[]):
            command, error = main._copy_plan(
                master, "slave", "market", "AUDUSD", "BUY", 0.6600, 0.6500
            )
        self.assertIsNone(command)
        self.assertIn("already at 3 positions", error)

    async def test_pending_order_on_slave_fills_third_slot(self):
        master, slave = self._accounts()
        slave.last_report = {
            "positions": "|".join([
                _position_report("EURUSD.m", "1"),
                _position_report("USDJPY.m", "2"),
            ]),
            "pending": "GBPUSD.m,9,BUY_LIMIT,1.25000,1.24000,1.28250",
        }
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=[]):
            command, error = main._copy_plan(
                master, "slave", "market", "AUDUSD", "BUY", 0.6600, 0.6500
            )
        self.assertIsNone(command)
        self.assertIn("already at 3 positions", error)

    async def test_queued_pending_copy_counts_as_inflight_slot(self):
        master, slave = self._accounts()
        slave.last_report = {
            "positions": "|".join([
                _position_report("EURUSD.m", "1"),
                _position_report("USDJPY.m", "2"),
            ]),
        }
        legs = [{"link_kind": "pending", "status": "queued"}]
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=legs):
            command, error = main._copy_plan(
                master, "slave", "market", "AUDUSD", "BUY", 0.6600, 0.6500
            )
        self.assertIsNone(command)
        self.assertIn("already at 3 positions", error)

    async def test_losses_lower_copy_position_limit(self):
        master, slave = self._accounts()
        slave.last_report = {
            "positions": "|".join([
                _position_report("EURUSD.m", "1"),
                _position_report("GBPUSD.m", "2"),
            ])
        }
        with patch.dict(main.accounts, {"master": master, "slave": slave}, clear=True), \
             patch.object(main.db, "list_copy_legs_for_slave", return_value=[]):
            slave.daily_loss_count = 1
            command, error = main._copy_plan(
                master, "slave", "market", "AUDUSD", "BUY", 0.6600, 0.6500
            )
            self.assertIsNone(command)
            self.assertIn("already at 2 positions", error)

            # With two losses only one live position is allowed.
            slave.daily_loss_count = 2
            command, error = main._copy_plan(
                master, "slave", "market", "AUDUSD", "BUY", 0.6600, 0.6500
            )
        self.assertIsNone(command)
        self.assertIn("already at 1 position", error)


class CommandsAndMobileLimitTests(unittest.IsolatedAsyncioTestCase):
    async def test_commands_send_risk_and_graduated_maxpos(self):
        acc = main.AccountState(
            login="123", phase="challenge", risk_pct=1.0, symbols=["EURUSD"],
        )
        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "bridge_token_ok", return_value=True):
            for losses, expected in (
                (0, "MAXPOS 3"),
                (1, "MAXPOS 2"),
                (2, "MAXPOS 1"),
                # Executors read 0 as unlimited, so the 3-loss case stays at 1
                # while the backend blocks the account and sends CLOSE_LOSERS_BE.
                (3, "MAXPOS 1"),
            ):
                acc.daily_loss_count = losses
                response = await main.commands(token="t", account="123")
                body = response.body.decode()
                self.assertIn("RISK 1.0", body)
                self.assertIn(expected, body)
                self.assertIn("RRR 3.25", body)

    async def test_mobile_account_max_positions_tracks_losses(self):
        acc = main.AccountState(login="123", phase="challenge", risk_pct=1.0)
        acc.daily_loss_count = 1
        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "_mobile_auth", return_value=True):
            payload = await main.mobile_accounts(FakeRequest())
        row = next(a for a in payload["accounts"] if a["login"] == "123")
        self.assertEqual(row["max_positions"], 2)
        self.assertEqual(row["max_losses_per_day"], 3)
        self.assertEqual(row["risk_pct"], 1.0)


class MobileBreakevenEndpointTests(unittest.IsolatedAsyncioTestCase):
    async def test_breakeven_action_queues_command(self):
        acc = main.AccountState(login="123", phase="challenge")
        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "_mobile_auth", return_value=True):
            result = await main.mobile_trade(
                FakeRequest({"account": "123", "action": "breakeven", "ticket": "77"})
            )
        self.assertTrue(result["ok"])
        self.assertEqual(acc.queue, ["BREAKEVEN 77"])

    async def test_dedicated_breakeven_endpoint_queues_command(self):
        acc = main.AccountState(login="123", phase="funded")
        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "_mobile_auth", return_value=True):
            result = await main.mobile_trade_breakeven(
                FakeRequest({"account": "123", "ticket": 88})
            )
        self.assertTrue(result["ok"])
        self.assertEqual(acc.queue, ["BREAKEVEN 88"])

    async def test_breakeven_requires_auth_and_ticket(self):
        acc = main.AccountState(login="123")
        with patch.dict(main.accounts, {"123": acc}, clear=True):
            with patch.object(main, "_mobile_auth", return_value=False):
                with self.assertRaises(HTTPException) as ctx:
                    await main.mobile_trade_breakeven(
                        FakeRequest({"account": "123", "ticket": "77"})
                    )
            self.assertEqual(ctx.exception.status_code, 401)
            with patch.object(main, "_mobile_auth", return_value=True):
                with self.assertRaises(HTTPException) as ctx:
                    await main.mobile_trade_breakeven(
                        FakeRequest({"account": "123"})
                    )
            self.assertEqual(ctx.exception.status_code, 400)
        self.assertEqual(acc.queue, [])

    async def test_read_only_account_cannot_queue_breakeven(self):
        acc = main.AccountState(login="ro")
        with patch.dict(main.accounts, {"ro": acc}, clear=True), \
             patch.object(main, "_mobile_auth", return_value=True), \
             patch.object(main, "_MOBILE_READ_ONLY", {"ro"}):
            with self.assertRaises(HTTPException) as ctx:
                await main.mobile_trade_breakeven(
                    FakeRequest({"account": "ro", "ticket": "9"})
                )
        self.assertEqual(ctx.exception.status_code, 403)
        self.assertEqual(acc.queue, [])

    async def test_breakeven_action_requires_ticket(self):
        acc = main.AccountState(login="123")
        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "_mobile_auth", return_value=True):
            with self.assertRaises(HTTPException) as ctx:
                await main.mobile_trade(
                    FakeRequest({"account": "123", "action": "breakeven"})
                )
        self.assertEqual(ctx.exception.status_code, 400)
        self.assertEqual(acc.queue, [])

    async def test_breakeven_rejects_non_numeric_ticket(self):
        acc = main.AccountState(login="123")
        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "_mobile_auth", return_value=True):
            for bad in ("77\nCLOSE_ALL", "abc", "-1", "0", "7.5"):
                with self.assertRaises(HTTPException) as ctx:
                    await main.mobile_trade_breakeven(
                        FakeRequest({"account": "123", "ticket": bad})
                    )
                self.assertEqual(ctx.exception.status_code, 400)
        self.assertEqual(acc.queue, [])


class TradeClosedBreakevenTests(unittest.IsolatedAsyncioTestCase):
    async def _send_close(self, reason, profit):
        acc = main.AccountState(login="123", phase="challenge")
        acc.daily_loss_count = 0
        now = int(time.time())
        form = (
            "account=123&token=t&message="
            + f"TRADE_CLOSED EURUSD 7 {reason} 0.10 {profit} {now}".replace(" ", "+")
        ).encode()

        def no_events(*args, **kwargs):
            return None

        async def fake_alert(*args, **kwargs):
            return None

        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "bridge_token_ok", return_value=True), \
             patch.object(main, "maybe_reset_day"), \
             patch.object(main, "copy_on_master_event", no_events), \
             patch.object(main, "copy_on_slave_event", no_events), \
             patch.object(main, "persist_account"), \
             patch.object(main, "send_alert", fake_alert), \
             patch.object(main.db, "trade_exists", return_value=False), \
             patch.object(main.db, "insert_trade", return_value=True):
            response = await main.event(FakeRequest(form=form))
        return acc, response.status_code

    async def test_breakeven_exit_does_not_count_as_loss(self):
        for reason in ("BE", "BREAKEVEN"):
            acc, status = await self._send_close(reason, "-0.10")
            self.assertEqual(status, 200)
            self.assertEqual(acc.daily_loss_count, 0)
            self.assertFalse(main.is_blocked(acc))
            self.assertEqual(acc.trade_log[-1]["reason"], reason)
            self.assertFalse(any(cmd.startswith("CLOSE_LOSERS_BE") for cmd in acc.queue))
        self.assertEqual(main.REASON_LABELS["BE"], "Breakeven exit")

    async def test_ordinary_stop_loss_still_counts(self):
        acc, status = await self._send_close("SL", "-0.10")
        self.assertEqual(status, 200)
        self.assertEqual(acc.daily_loss_count, 1)

    async def test_third_ordinary_loss_blocks_and_protects(self):
        acc = main.AccountState(login="123", phase="challenge")
        acc.daily_loss_count = main.MAX_LOSSES_PER_DAY - 1
        now = int(time.time())
        form = (
            "account=123&token=t&message="
            + f"TRADE_CLOSED EURUSD 7 SL 0.10 -1.00 {now}".replace(" ", "+")
        ).encode()

        def no_events(*args, **kwargs):
            return None

        async def fake_alert(*args, **kwargs):
            return None

        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "bridge_token_ok", return_value=True), \
             patch.object(main, "maybe_reset_day"), \
             patch.object(main, "copy_on_master_event", no_events), \
             patch.object(main, "copy_on_slave_event", no_events), \
             patch.object(main, "persist_account"), \
             patch.object(main, "send_alert", fake_alert), \
             patch.object(main.db, "trade_exists", return_value=False), \
             patch.object(main.db, "insert_trade", return_value=True):
            await main.event(FakeRequest(form=form))
        self.assertEqual(acc.daily_loss_count, main.MAX_LOSSES_PER_DAY)
        self.assertTrue(main.is_blocked(acc))
        self.assertIn("CLOSE_LOSERS_BE", acc.queue)


class MobileDirectionalExposureTests(unittest.IsolatedAsyncioTestCase):
    async def test_mobile_open_blocks_same_direction_and_allows_opposite(self):
        acc = main.AccountState(
            login="123", phase="challenge", suffix=".m", symbols=["EURUSD.m"]
        )
        acc.last_report = {"positions": _position_report("EURUSD.m", side="BUY")}

        async def fake_confirm(*args, **kwargs):
            return True, "77", ""

        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "resolve_trade_symbol",
                          return_value=("EURUSD.m", None)), \
             patch.object(main, "is_market_closed_for", return_value=False), \
             patch.object(main, "_queue_and_confirm", fake_confirm):
            with self.assertRaises(HTTPException) as ctx:
                await main._mobile_open(acc, {
                    "side": "BUY", "symbol": "EURUSD", "sl": 1.08,
                })
            self.assertEqual(ctx.exception.status_code, 403)
            self.assertIn("One BUY per pair", ctx.exception.detail)

            result = await main._mobile_open(acc, {
                "side": "SELL", "symbol": "EURUSD", "sl": 1.12,
            })
        self.assertTrue(result["ok"])
        self.assertEqual(result["ticket"], "77")


class PartialBreakevenAlertTests(unittest.IsolatedAsyncioTestCase):
    async def test_partial_be_alert_shows_cut_and_breakeven_without_loss(self):
        acc = main.AccountState(login="123", phase="challenge")
        acc.daily_loss_count = 0
        form = (
            "account=123&token=t&message="
            + "PARTIAL_BE EURUSD 7 cut_lots=0.10 remaining_lots=0.10 be=1.10000"
        ).replace(" ", "+").encode()
        alerts = []

        async def fake_alert(text):
            alerts.append(text)

        with patch.dict(main.accounts, {"123": acc}, clear=True), \
             patch.object(main, "bridge_token_ok", return_value=True), \
             patch.object(main, "maybe_reset_day"), \
             patch.object(main, "send_alert", fake_alert):
            response = await main.event(FakeRequest(form=form))
        self.assertEqual(response.status_code, 200)
        self.assertEqual(acc.daily_loss_count, 0)
        self.assertEqual(acc.queue, [])
        self.assertEqual(len(alerts), 1)
        self.assertIn("Partial at 1.25R — EURUSD", alerts[0])
        self.assertIn("Cut 50%: 0.10 lots", alerts[0])
        self.assertIn("Stop moved to breakeven: 1.10000", alerts[0])


if __name__ == "__main__":
    unittest.main()
