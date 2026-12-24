export interface TagSummary {
  id: number;
  name: string;
  taskCount: number;
  color: string;
}

/** An error whose message is safe to show: the server's problem `detail`. */
export class ProblemError extends Error {}

const GENERIC = 'Something went wrong. Please try again.';

/** URL of one tag. The id ends up in a request path, so anything but a positive integer is refused. */
export function tagUrl(id: number): string {
  if (!Number.isSafeInteger(id) || id <= 0) throw new Error(`Invalid tag id: ${id}`);
  return `/api/tags/${id}`;
}

async function handle<T>(response: Response): Promise<T> {
  if (!response.ok) {
    let detail: string | undefined;
    if (response.headers.get('Content-Type')?.includes('json')) {
      try {
        detail = ((await response.json()) as { detail?: string }).detail;
      } catch {
        // not parseable: fall through to the generic message
      }
    }
    throw detail ? new ProblemError(detail) : new Error(GENERIC);
  }
  return (response.status === 204 ? undefined : await response.json()) as T;
}

export const tagsApi = {
  list: (): Promise<TagSummary[]> => fetch('/api/tags').then((r) => handle<TagSummary[]>(r)),

  suggest: (prefix: string, signal?: AbortSignal): Promise<TagSummary[]> =>
    fetch(`/api/tags?prefix=${encodeURIComponent(prefix)}`, { signal }).then((r) => handle<TagSummary[]>(r)),

  rename: async (id: number, name: string): Promise<TagSummary> =>
    fetch(tagUrl(id), {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name }),
    }).then((r) => handle<TagSummary>(r)),

  changeColor: async (id: number, color: string): Promise<TagSummary> =>
    fetch(`${tagUrl(id)}/color`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ color }),
    }).then((r) => handle<TagSummary>(r)),

  remove: async (id: number): Promise<void> => fetch(tagUrl(id), { method: 'DELETE' }).then((r) => handle<void>(r)),
};

export const GENERIC_ERROR = GENERIC;
