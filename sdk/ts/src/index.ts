import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

export type FrictionZone = "green" | "amber" | "red";
export type VisorEventType = "LOCK" | "UNLOCK" | "COMMIT" | "FRICTION" | "ABORT";

export interface SerializableRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface SemanticTarget {
  id: string;
  title: string;
  subtitle?: string;
  kind?: string;
  destructive?: boolean;
  bounds: SerializableRect;
  source?: string;
}

export interface VisorEvent {
  id: string;
  type: VisorEventType;
  timestamp: number;
  targetId?: string;
  label?: string;
  bounds?: SerializableRect;
  method?: string;
  reason?: string;
  friction?: number;
  zone?: FrictionZone;
}

export interface VisorStatus {
  running: boolean;
  cameraActive: boolean;
  faceDetected: boolean;
  lockedTargetId?: string;
  lockedTargetLabel?: string;
  friction: number;
  zone: FrictionZone;
  calibratedSamples: number;
  fps: number;
  pointerFallback: boolean;
}

export interface VisorClientOptions {
  host?: string;
  port?: number;
  token?: string;
}

export function loadLocalToken(): string | undefined {
  try {
    const raw = readFileSync(join(homedir(), ".visor", "token"), "utf-8").trim();
    return raw.length > 0 ? raw : undefined;
  } catch {
    return undefined;
  }
}

export class VisorClient {
  public readonly baseUrl: string;
  private readonly token?: string;

  constructor(options: VisorClientOptions = {}) {
    const host = options.host ?? "127.0.0.1";
    const port = options.port ?? 47777;
    this.baseUrl = `http://${host}:${port}`;
    this.token = options.token ?? process.env.VISOR_TOKEN ?? loadLocalToken();
  }

  private headers(extra: Record<string, string> = {}): Record<string, string> {
    return this.token ? { Authorization: `Bearer ${this.token}`, ...extra } : extra;
  }

  async status(): Promise<VisorStatus> {
    const res = await fetch(`${this.baseUrl}/status`, { headers: this.headers() });
    if (!res.ok) throw new Error(`Visor /status failed: ${res.status}`);
    return (await res.json()) as VisorStatus;
  }

  async pushTargets(targets: SemanticTarget[]): Promise<void> {
    const res = await fetch(`${this.baseUrl}/targets`, {
      method: "POST",
      headers: this.headers({ "Content-Type": "application/json" }),
      body: JSON.stringify(
        targets.map((t) => ({
          subtitle: "",
          kind: "external",
          destructive: false,
          source: "external",
          ...t,
        }))
      ),
    });
    if (!res.ok) throw new Error(`Visor /targets failed: ${res.status}`);
  }

  async clearTargets(): Promise<void> {
    const res = await fetch(`${this.baseUrl}/targets`, {
      method: "DELETE",
      headers: this.headers(),
    });
    if (!res.ok) throw new Error(`Visor DELETE /targets failed: ${res.status}`);
  }

  async *stream(signal?: AbortSignal): AsyncGenerator<VisorEvent> {
    const res = await fetch(`${this.baseUrl}/events`, {
      headers: this.headers({ Accept: "text/event-stream" }),
      signal,
    });
    if (!res.ok || !res.body) {
      throw new Error(`Visor /events failed: ${res.status}`);
    }
    const reader = res.body.getReader();
    const decoder = new TextDecoder();
    let buffer = "";

    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      buffer += decoder.decode(value, { stream: true });
      const lines = buffer.split("\n");
      buffer = lines.pop() ?? "";
      for (const line of lines) {
        const trimmed = line.trim();
        if (!trimmed.startsWith("data: ")) continue;
        try {
          yield JSON.parse(trimmed.slice(6)) as VisorEvent;
        } catch {
          // ignore malformed SSE chunk
        }
      }
    }
  }
}
