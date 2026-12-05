import layout from '../data/satie-gymnopedie-1.layout.json' with { type: 'json' };
import { measureAt, type Piece } from '../music.ts';

export const scoreLayout = layout;
const byMeasure = new Map(layout.measures.map((region) => [region.number, region]));

/** Printed-source regions; performed repeats resolve through the shared native measure occurrence. */
export function scoreMeasureAt(piece: Piece, seconds: number) {
  if (piece.id !== layout.pieceId || piece.scorePDF !== layout.scorePDF) return undefined;
  const measure = measureAt(piece, seconds);
  if (!measure) return undefined;
  const region = byMeasure.get(measure.number);
  if (!region || piece.scorePages?.[region.page] !== layout.pages[region.page]?.image) return undefined;
  return { measure, region };
}
