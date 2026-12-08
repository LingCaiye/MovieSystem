import { http } from '@kit.NetworkKit';

import { hilog } from '@kit.PerformanceAnalysisKit';

// 使用 hdc rport 时保留此地址，直连 Ubuntu 时换成虚拟机可达的 IP。
export const API_BASE_URL: string = 'http://127.0.0.1:8080/api/v1';

interface ApiResponse<T> {
  code: string;
  message: string;
  data: T;
  traceId: string;
}

export interface Page<T> {
  items: T[];
  page: number;
  pageSize: number;
  total: number;
}

export interface User {
  role: string;
  userId: string;
  phone: string;
  nickname: string;
}

export interface LoginResult {
  token: string;
  user: User;
}

export interface Movie {
  movieId: string;
  title: string;
  posterUrl: string;
  duration: number;
  genre: string;
  rating: string;
  releaseDate: string;
  director: string;
  actors: string;
  synopsis: string;
  status: string;
}

export interface Screening {
  screeningId: string;
  cinemaName: string;
  hallName: string;
  startTime: string;
  basePrice: string;
  language: string;
  screenType: string;
}

export interface SeatPosition {
  row: number;
  col: number;
}

export interface PricedSeat extends SeatPosition {
  seatType: string;
  unitPrice: string;
}

export interface Seat extends PricedSeat {
  status: string;
}

export interface SeatMap {
  screening: Screening;
  rows: string[];
  seats: Seat[];
  priceVersion: number;
}

export interface OrderSummary {
  orderId: string;
  status: string;
  totalAmount: string;
  movieTitle: string;
  cinemaName: string;
  hallName: string;
  screeningStart: string;
  payDeadline: string;
}

export interface Order extends OrderSummary {
  seats: PricedSeat[];
  ticketCode: string;
}

interface Credentials {
  phone: string;
  password: string;
  nickname?: string;
}

export interface OrderInput {
  screeningId: string;
  priceVersion: number;
  seats: SeatPosition[];
}

export class ApiError extends Error {
  public readonly status: number;
  public readonly code: string;

  constructor(message: string, status: number, code: string = '') {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export class MovieApi {
  private token: string = '';

  async login(phone: string, password: string): Promise<LoginResult> {
    const body: Credentials = { phone, password };
    const result = await this.request<LoginResult>('/auth/login', http.RequestMethod.POST, body);
    this.token = result.token;
    return result;
  }

  register(phone: string, password: string, nickname: string): Promise<User> {
    const body: Credentials = { phone, password, nickname };
    return this.request<User>('/auth/register', http.RequestMethod.POST, body);
  }

  async logout(): Promise<void> {
    await this.request<null>('/auth/logout', http.RequestMethod.POST);
    this.clearSession();
  }

  clearSession(): void {
    this.token = '';
  }

  movies(page: number): Promise<Page<Movie>> {
    return this.request<Page<Movie>>(`/movies?page=${page}&pageSize=20`);
  }

  movie(movieId: string): Promise<Movie> {
    return this.request<Movie>(`/movies/${movieId}`);
  }

  screenings(movieId: string, page: number): Promise<Page<Screening>> {
    return this.request<Page<Screening>>(`/screenings?movieId=${movieId}&page=${page}&pageSize=20`);
  }

  seats(screeningId: string): Promise<SeatMap> {
    return this.request<SeatMap>(`/screenings/${screeningId}/seats`);
  }

  createOrder(body: OrderInput, key: string): Promise<Order> {
    return this.request<Order>('/orders', http.RequestMethod.POST, body, key);
  }

  orders(page: number): Promise<Page<OrderSummary>> {
    return this.request<Page<OrderSummary>>(`/orders?page=${page}&pageSize=20`);
  }

  order(orderId: string): Promise<Order> {
    return this.request<Order>(`/orders/${orderId}`);
  }

  changeOrder(orderId: string, action: 'pay' | 'cancel' | 'refund'): Promise<Order> {
    return this.request<Order>(`/orders/${orderId}/${action}`, http.RequestMethod.POST);
  }

  protected async request<T>(path: string, method: http.RequestMethod = http.RequestMethod.GET,
    body?: Object, idempotencyKey?: string): Promise<T> {
    const headers: Record<string, string> = { 'Accept': 'application/json' };
    if (this.token) {
      headers['Authorization'] = `Bearer ${this.token}`;
    }
    if (body !== undefined) {
      headers['Content-Type'] = 'application/json';
    }
    if (idempotencyKey !== undefined) {
      headers['Idempotency-Key'] = idempotencyKey;
    }

    let status: number;
    let responseText: string;
    try {
      const request = http.createHttp();
      try {
        const options: http.HttpRequestOptions = {
          method: method,
          header: headers,
          expectDataType: http.HttpDataType.STRING,
          connectTimeout: 5000,
          readTimeout: 10000
        };
        if (body !== undefined) { options.extraData = JSON.stringify(body); }
        const response = await request.request(API_BASE_URL + path, options);
        status = response.responseCode;
        responseText = response.result as string;
      } finally {
        request.destroy();
      }
    } catch (error) {
      const reason: string = error.message || '未收到 HTTP 响应';
      const detail: string = error.code !== undefined ? String(error.code) + ' ' + reason : reason;
      hilog.warn(0x0000, 'MovieApi', '%{public}s %{public}s %{public}s', method, path, detail);
      throw new ApiError(`无法连接后端（${detail}），请检查接口地址和端口`, 0);
    }
    let result: ApiResponse<T>;
    try {
      result = JSON.parse(responseText) as ApiResponse<T>;
      if (result === null || typeof result.code !== 'string' || typeof result.traceId !== 'string') {
        throw new Error('Unexpected API response');
      }
    } catch (_) {
      hilog.warn(0x0000, 'MovieApi', '%{public}s %{public}s HTTP %{public}d 返回格式无效', method, path, status);
      throw new ApiError(`接口响应格式无效（HTTP ${status}），请检查 /api/v1 地址`, status);
    }
    hilog.info(0x0000, 'MovieApi', '%{public}s %{public}s HTTP %{public}d %{public}s traceId=%{public}s',
      method, path, status, result.code, result.traceId);
    if (status < 200 || status >= 300 || result.code !== 'OK') {
      throw new ApiError(`${result.message}（${result.code}，traceId: ${result.traceId}）`, status, result.code);
    }
    return result.data;
  }
}
