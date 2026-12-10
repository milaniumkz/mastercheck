import { requireCondition as check } from './support.mjs';
import { defaultCommissionBps } from './jobs.mjs';

const boards = {
  moderator: [
    ['Анкеты на проверке', "SELECT count(*)::int AS value FROM applications WHERE status = 'review'"],
    ['Одобренные анкеты', "SELECT count(*)::int AS value FROM applications WHERE status = 'approved'"],
    ['На доработке', "SELECT count(*)::int AS value FROM applications WHERE status = 'changes'"],
  ],
  support: [
    ['Открытые претензии', 'SELECT count(*)::int AS value FROM jobs WHERE dispute_open'],
    ['На проверке возврата', "SELECT count(*)::int AS value FROM disputes WHERE status = 'return_review'"],
  ],
  inspector: [
    ['Оплаченные выезды', "SELECT count(*)::int AS value FROM inspections WHERE status = 'paid'"],
  ],
  finance_sender: [
    ['Запросы выплат', "SELECT count(*)::int AS value FROM payouts WHERE status = 'requested'"],
    ['Возвраты на сверке', "SELECT count(*)::int AS value FROM refunds WHERE status = 'return_pending'"],
  ],
  finance_reviewer: [
    ['Счета на сверке', "SELECT count(*)::int AS value FROM payments WHERE status = 'pending'"],
    ['Переводы на сверке', "SELECT count(*)::int AS value FROM payouts WHERE status = 'transfer_submitted'"],
    ['Возвраты на сверке', "SELECT count(*)::int AS value FROM refunds WHERE status = 'return_pending'"],
  ],
};

export async function deskSummary(db, actor) {
  const board = Object.hasOwn(boards, actor.operator_role) && boards[actor.operator_role];
  check(board, 403, 'Доступ к кабинету ограничен');
  const metrics = [];
  for (const [label, sql] of board) {
    const { rows: [{ value }] } = await db.query(sql);
    metrics.push({ label, value });
  }
  return { metrics, commissionRateBps: defaultCommissionBps };
}
