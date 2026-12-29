import { LeakWatch } from './prompts';

/// What the app gets of the AI's answer: the text and how it ended. Which
/// model wrote it, how many tokens it took and request ids stay here.

interface Event {
  type?: string;
  index?: number;
  delta?: { type?: string; text?: string; stop_reason?: string | null };
  error?: { type?: string };
}

const line = (e: { type: string }) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`;

export class AnswerFilter {
  private buf = '';
  private decoder = new TextDecoder();
  private encoder = new TextEncoder();
  private watch = new LeakWatch();
  /** The answer began to copy the instructions: nothing more is sent. */
  leaked = false;

  push(chunk: Uint8Array): Uint8Array {
    this.buf += this.decoder.decode(chunk, { stream: true });
    let out = '';
    let i: number;
    while (!this.leaked && (i = this.buf.indexOf('\n')) >= 0) {
      const l = this.buf.slice(0, i).trim();
      this.buf = this.buf.slice(i + 1);
      if (!l.startsWith('data:')) continue;
      try {
        out += this.event(JSON.parse(l.slice(5)) as Event);
      } catch {
        // Not an event: nothing the app could use.
      }
    }
    return this.encoder.encode(out);
  }

  private event(e: Event): string {
    switch (e.type) {
      case 'message_start':
      case 'message_stop':
      case 'ping':
        return line({ type: e.type });
      case 'content_block_delta': {
        if (e.delta?.type !== 'text_delta') return '';
        const text = e.delta.text ?? '';
        if (this.watch.push(text)) {
          this.leaked = true;
          return line({ type: 'error', error: { type: 'api_error', message: 'answer_withheld' } } as never);
        }
        return line({ type: e.type, index: e.index ?? 0, delta: { type: 'text_delta', text } } as never);
      }
      case 'message_delta':
        return e.delta?.stop_reason
          ? line({ type: e.type, delta: { stop_reason: e.delta.stop_reason } } as never)
          : '';
      case 'error': {
        // The app tries again when the AI is only busy.
        const busy = e.error?.type === 'overloaded_error';
        return line({
          type: 'error',
          error: { type: busy ? 'overloaded_error' : 'api_error', message: 'ai_error' },
        } as never);
      }
    }
    return '';
  }
}
