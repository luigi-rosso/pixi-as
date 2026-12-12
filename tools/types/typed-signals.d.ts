// What the porting tool knows of typed-signals: the part lib/signal.as implements.
export interface SignalConnection {
  enabled: boolean;
  disconnect(): boolean;
}

export class Signal<THandler extends (...args: any[]) => any> {
  connect(callback: THandler, order?: number): SignalConnection;
  disconnect(callback: THandler): boolean;
  disconnectAll(): void;
  emit(...args: Parameters<THandler>): void;
  getConnectionsCount(): number;
  hasConnections(): boolean;
}
