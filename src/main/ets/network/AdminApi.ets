import { http } from '@kit.NetworkKit';
import { MovieApi, Movie, Page, Screening, Order, OrderSummary } from './MovieApi';

export interface MovieFields {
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
  version?: number;
}
export interface ManagedMovie extends Movie { version: number; }
export interface CinemaFields {
  name: string;
  address: string;
  phone: string;
  city: string;
  version?: number;
}
export interface Cinema extends CinemaFields { cinemaId: string; }
export interface HallFields {
  cinemaId: number;
  name: string;
  seatLayout: string[];
  version?: number;
}
export interface Hall {
  hallId: string;
  cinemaId: string;
  name: string;
  seatLayout: string[];
  version: number;
}
interface Halls { items: Hall[]; }
export interface ScreeningFields {
  movieId: string;
  cinemaId: string;
  hallId: string;
  startTime: string;
  basePrice: string;
  language: string;
  screenType: string;
  version?: number;
}
export interface ManagedScreening extends Screening {
  movieId: string;
  movieTitle: string;
  cinemaId: string;
  hallId: string;
  status: string;
  version?: number;
}
interface StopRequest { version: number; status: string; }
export interface Statistics {
  screeningCount: number;
  orderCount: number;
  ticketCount: number;
  refundTicketCount: number;
  salesAmount: string;
  refundAmount: string;
  netAmount: string;
}
export const ADMIN_PAGE_SIZE = 20;
function paging(page: number): string {
  return `page=${page}&pageSize=${ADMIN_PAGE_SIZE}`;
}
export class AdminApi extends MovieApi {
  adminMovies(page: number): Promise<Page<ManagedMovie>> {
    return this.request<Page<ManagedMovie>>('/admin/movies?' + paging(page));
  }
  adminCinemas(page: number): Promise<Page<Cinema>> {
    return this.request<Page<Cinema>>('/admin/cinemas?' + paging(page));
  }
  async adminHalls(cinemaId: string): Promise<Hall[]> {
    const data = await this.request<Halls>('/admin/halls?cinemaId=' + encodeURIComponent(cinemaId));
    return data.items;
  }
  adminScreenings(page: number): Promise<Page<ManagedScreening>> {
    return this.request<Page<ManagedScreening>>('/admin/screenings?' + paging(page));
  }
  adminOrders(page: number, status: string): Promise<Page<OrderSummary>> {
    return this.request<Page<OrderSummary>>('/admin/orders?' + paging(page) + '&status=' + encodeURIComponent(status));
  }
  adminOrder(id: string): Promise<Order> {
    return this.request<Order>('/admin/orders/' + id);
  }
  statistics(from: string, to: string, cinema: string): Promise<Statistics> {
    const range = 'dateFrom=' + encodeURIComponent(from) + '&dateTo=' + encodeURIComponent(to);
    return this.request<Statistics>('/admin/statistics?' + range + (cinema ? '&cinemaId=' + encodeURIComponent(cinema) : ''));
  }
  async save(resource: 'movies' | 'cinemas' | 'halls' | 'screenings', id: string,
    fields: MovieFields | CinemaFields | HallFields | ScreeningFields): Promise<void> {
    const path = '/admin/' + resource + (id ? '/' + id : '');
    await this.request<Object>(path, http.RequestMethod.POST, fields);
  }
  async stopScreening(id: string, version: number): Promise<void> {
    const fields: StopRequest = { status: 'Stopped', version };
    await this.request<Object>('/admin/screenings/' + id, http.RequestMethod.POST, fields);
  }
  async deleteScreening(id: string): Promise<void> {
    await this.request<Object>('/admin/screenings/' + id, http.RequestMethod.DELETE);
  }
}
