import { CircProject } from '../core/CircProject';
import { CircXmlReader } from '../core/CircXmlReader';

/** Preferences keys dedicated to the .circ document panel (separate from the legacy JSON editor). */
export const CIRC_DOC_DRAFT_KEY: string = 'circ_document_draft';
export const CIRC_DOC_SNAPSHOT_KEY: string = 'circ_document_recovery_snapshot';
export const CIRC_DOC_COMPLETED_KEY: string = 'circ_document_recovery_completed';
export const CIRC_DOC_RECENT_KEY: string = 'circ_document_recent_projects';
export const CIRC_DOC_RECENT_KIND: string = 'circ-xml';
export const CIRC_DOC_RECENT_ID_PREFIX: string = 'circ:';
export const CIRC_DOC_DRAFT_VERSION: number = 1;

/** Private draft envelope: serialized .circ XML plus workspace metadata. */
export interface CircDocumentDraft {
  version: number;
  xml: string;
  circuitName: string;
  savedAt: number;
  sourceTemplate: string;
}

interface CircDocumentDraftJson {
  version?: number;
  xml?: string;
  circuitName?: string;
  savedAt?: number;
  sourceTemplate?: string;
}

/**
 * Pure codec/validation helpers for .circ drafts and recent-document payloads.
 * Malformed JSON, missing fields, wrong versions and unparsable XML all return
 * null so callers can safely ignore corrupted drafts.
 */
export class CircDocumentDraftCodec {
  static encode(xml: string, circuitName: string, savedAt: number, sourceTemplate: string): string {
    const draft: CircDocumentDraft = {
      version: CIRC_DOC_DRAFT_VERSION,
      xml: xml,
      circuitName: circuitName,
      savedAt: savedAt >= 0 && Number.isFinite(savedAt) ? savedAt : 0,
      sourceTemplate: sourceTemplate
    };
    return JSON.stringify(draft);
  }

  static decode(raw: string): CircDocumentDraft | null {
    if (raw.length === 0) {
      return null;
    }
    let parsed: CircDocumentDraftJson | null = null;
    try {
      parsed = JSON.parse(raw) as CircDocumentDraftJson;
    } catch (err) {
      return null;
    }
    if (parsed === null || parsed === undefined) {
      return null;
    }
    if (typeof parsed.version !== 'number' || parsed.version !== CIRC_DOC_DRAFT_VERSION) {
      return null;
    }
    if (typeof parsed.xml !== 'string' || parsed.xml.trim().length === 0) {
      return null;
    }
    if (typeof parsed.circuitName !== 'string') {
      return null;
    }
    if (typeof parsed.savedAt !== 'number' || !Number.isFinite(parsed.savedAt) ||
      parsed.savedAt < 0) {
      return null;
    }
    if (typeof parsed.sourceTemplate !== 'string') {
      return null;
    }
    return {
      version: parsed.version,
      xml: parsed.xml,
      circuitName: parsed.circuitName,
      savedAt: parsed.savedAt,
      sourceTemplate: parsed.sourceTemplate
    };
  }

  /** Decodes the envelope and parses its embedded .circ XML; null when invalid. */
  static decodeProject(raw: string): CircProject | null {
    const draft: CircDocumentDraft | null = CircDocumentDraftCodec.decode(raw);
    if (draft === null) {
      return null;
    }
    try {
      const project: CircProject = CircXmlReader.read(draft.xml);
      if (project.circuits.length === 0) {
        return null;
      }
      return project;
    } catch (err) {
      return null;
    }
  }

  /** Stable content identity without the draft timestamp. */
  static contentKey(xml: string, circuitName: string, sourceTemplate: string): string {
    return xml + '\n' + circuitName + '\n' + sourceTemplate;
  }

  /** Derives a readable source-template label from a picked document URI. */
  static sourceLabel(uri: string, fallback: string): string {
    let raw: string = uri.trim();
    if (raw.length === 0) {
      return fallback;
    }
    const slash: number = raw.lastIndexOf('/');
    if (slash >= 0 && slash + 1 < raw.length) {
      raw = raw.substring(slash + 1);
    }
    const query: number = raw.indexOf('?');
    if (query > 0) {
      raw = raw.substring(0, query);
    }
    try {
      const decoded: string = decodeURIComponent(raw);
      if (decoded.trim().length > 0) {
        return decoded;
      }
    } catch (err) {
      if (raw.trim().length > 0) {
        return raw;
      }
    }
    return fallback;
  }
}
