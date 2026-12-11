import { createHash, randomUUID } from 'node:crypto';
import sharp from 'sharp';
import { first } from './db.mjs';
import { job, party } from './jobs.mjs';
import { requireCondition as check } from './support.mjs';

export const maxImageBytes = 1024 * 1024;
const pngSignature = Buffer.from('89504e470d0a1a0a', 'hex');

function metadata(row) {
  return { id: row.id, size: row.size, createdAt: row.created_at.toISOString() };
}

async function readableDispute(db, actor, id) {
  const dispute = await first(db, 'SELECT * FROM disputes WHERE id = $1', [id]);
  check(dispute, 404, 'Претензия не найдена');
  const order = await job(db, dispute.job_id, false);
  if (actor.operator_role !== 'support') party(order, actor);
  return dispute;
}

export async function photoBytes(encoded) {
  const source = Buffer.from(encoded, 'base64');
  check(source.length <= maxImageBytes && source.toString('base64') === encoded, 400, 'Допустимый размер фотографии — до 1 МБ');
  const jpeg = source[0] === 0xff && source[1] === 0xd8 && source[2] === 0xff;
  check(jpeg || source.subarray(0, 8).equals(pngSignature), 400, 'Выберите фотографию JPEG или PNG');
  try {
    return await sharp(source, { limitInputPixels: 12_000_000, failOn: 'warning' })
      .rotate()
      .resize({ width: 1280, height: 1280, fit: 'inside', withoutEnlargement: true })
      .flatten({ background: '#ffffff' })
      .jpeg({ quality: 80 })
      .toBuffer();
  } catch {
    check(false, 400, 'Не удалось обработать фотографию. Выберите другой JPEG или PNG');
  }
}

export async function addEvidence(db, actor, body, id) {
  const hint = await first(db, 'SELECT job_id FROM disputes WHERE id = $1', [id]);
  check(hint, 404, 'Претензия не найдена');
  const order = await job(db, hint.job_id);
  party(order, actor, 'customer');
  const dispute = await first(db, 'SELECT status FROM disputes WHERE id = $1', [id]);
  check(order.dispute_open && dispute.status !== 'resolved', 409, 'Фотографии можно добавить к открытой претензии');
  const content = await photoBytes(body.imageBase64);
  check(content.length <= maxImageBytes, 400, 'Фотография после обработки превышает 1 МБ');
  const hash = createHash('sha256').update(content).digest('hex');
  const duplicate = await first(db, `
    SELECT id, octet_length(content) AS size, created_at
    FROM dispute_evidence WHERE dispute_id = $1 AND sha256 = $2
  `, [id, hash]);
  if (duplicate) return metadata(duplicate);
  const { count } = await first(db, 'SELECT count(*)::int AS count FROM dispute_evidence WHERE dispute_id = $1', [id]);
  check(count < 3, 409, 'К одной претензии можно добавить до трёх фотографий');
  const evidence = await first(db, `
    INSERT INTO dispute_evidence (id, dispute_id, uploaded_by, sha256, content)
    VALUES ($1, $2, $3, $4, $5) RETURNING id, octet_length(content) AS size, created_at
  `, [randomUUID(), id, actor.id, hash, content]);
  return metadata(evidence);
}

export async function listEvidence(db, actor, id) {
  await readableDispute(db, actor, id);
  const { rows } = await db.query(`
    SELECT id, octet_length(content) AS size, created_at
    FROM dispute_evidence WHERE dispute_id = $1 ORDER BY created_at, id
  `, [id]);
  return { items: rows.map(metadata) };
}

export async function readEvidence(db, actor, id) {
  const hint = await first(db, 'SELECT dispute_id FROM dispute_evidence WHERE id = $1', [id]);
  check(hint, 404, 'Фотография не найдена');
  await readableDispute(db, actor, hint.dispute_id);
  const row = await first(db, 'SELECT content FROM dispute_evidence WHERE id = $1', [id]);
  return { contentType: 'image/jpeg', imageBase64: row.content.toString('base64') };
}
