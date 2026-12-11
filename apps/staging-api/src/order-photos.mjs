import { randomUUID } from 'node:crypto';
import { first } from './db.mjs';
import { photoBytes } from './evidence.mjs';
import { submitReport } from './inspections.mjs';
import { handover, job, party } from './jobs.mjs';
import { requireCondition as check } from './support.mjs';

async function savePhoto(db, actor, jobId, content, { handoverId, reportId }) {
  check(content.length <= 1024 * 1024, 400, 'Фотография после обработки превышает 1 МБ');
  const id = randomUUID();
  await db.query(`
    INSERT INTO order_photos (id, job_id, uploaded_by, content, handover_id, report_id)
    VALUES ($1, $2, $3, $4, $5, $6)
  `, [id, jobId, actor.id, content, handoverId ?? null, reportId ?? null]);
  return id;
}

export async function submitHandoverPhoto(db, actor, { imageBase64, ...body }, id) {
  const result = await handover(db, actor, body, id);
  const entry = await first(db, 'SELECT id FROM handovers WHERE job_id = $1 ORDER BY revision DESC LIMIT 1', [id]);
  const photoId = await savePhoto(db, actor, id, await photoBytes(imageBase64), { handoverId: entry.id });
  return { ...result, handover: { ...result.handover, photoId } };
}

export async function submitReportPhoto(db, actor, { imageBase64, ...body }, id) {
  const result = await submitReport(db, actor, body, id);
  const visit = await first(db, 'SELECT job_id FROM inspections WHERE id = $1', [id]);
  const photoId = await savePhoto(db, actor, visit.job_id, await photoBytes(imageBase64), { reportId: result.id });
  return { ...result, photoId };
}

export async function readOrderPhoto(db, actor, id) {
  const row = await first(db, 'SELECT * FROM order_photos WHERE id = $1', [id]);
  check(row, 404, 'Фотография не найдена');
  if (row.uploaded_by !== actor.id) party(await job(db, row.job_id, false), actor);
  return { contentType: 'image/jpeg', imageBase64: row.content.toString('base64') };
}
