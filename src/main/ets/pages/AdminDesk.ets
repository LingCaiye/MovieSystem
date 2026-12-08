import { AdminApi, ManagedMovie, ManagedScreening, Cinema, Hall, MovieFields, CinemaFields,
  HallFields, ScreeningFields, Statistics, ADMIN_PAGE_SIZE } from '../network/AdminApi';
import { ApiError, OrderSummary, Order, Page, PricedSeat } from '../network/MovieApi';

export type AdminView = 'home' | 'movies' | 'cinemas' | 'halls' | 'screenings' | 'orders' | 'statistics' |
  'movieForm' | 'cinemaForm' | 'hallForm' | 'screeningForm' | 'ticket';
export function adminParent(view: AdminView): AdminView {
  switch (view) {
    case 'movieForm': return 'movies';
    case 'cinemaForm': case 'halls': return 'cinemas';
    case 'hallForm': return 'halls';
    case 'screeningForm': return 'screenings';
    case 'ticket': return 'orders';
    default: return 'home';
  }
}

class Draft {
  id: string = '';
  version?: number;
  title: string = '';
  posterUrl: string = '';
  duration: string = '';
  genre: string = '';
  rating: string = '';
  releaseDate: string = '';
  director: string = '';
  actors: string = '';
  synopsis: string = '';
  status: string = 'Coming';
  name: string = '';
  address: string = '';
  phone: string = '';
  city: string = '';
  layout: string = '';
  movieId: string = '';
  cinemaId: string = '';
  hallId: string = '';
  startTime: string = '';
  price: string = '';
  language: string = '国语';
  screenType: string = '2D';
}
const NAVY = '#172842';
const BLUE = '#075AC7';
const GRAY = '#52637B';
const WHITE = '#FFFFFF';

function today(): string {
  return new Date(Date.now() + 8 * 3600000).toISOString().slice(0, 10);
}

function movieStatus(value: string): string {
  return value === 'Coming' ? '待上映' : value === 'OnShow' ? '上映中' : '已下架';
}

function orderStatus(value: string): string {
  switch (value) {
    case 'Pending': return '待支付';
    case 'Paid': return '已支付';
    case 'Cancelled': return '已取消';
    case 'Expired': return '已超时';
    case 'Refunded': return '已退票';
    default: return '全部状态';
  }
}

function clockText(time: string): string {
  return time.replace('T', ' ').slice(0, 19);
}

async function allPages<T>(fetchPage: (page: number) => Promise<Page<T>>): Promise<T[]> {
  let page = 1;
  let result = await fetchPage(page);
  let items = result.items;
  while (page * result.pageSize < result.total && result.items.length > 0) {
    result = await fetchPage(++page);
    items = items.concat(result.items);
  }
  return items;
}

@Component
export struct AdminDesk {
  api: AdminApi = new AdminApi();
  nickname: string = '';
  @Link @Watch('viewChanged') view: AdminView;
  @Link busy: boolean;
  onSessionEnd: (message: string) => void = () => {};
  @State message: string = '';
  @State movies: ManagedMovie[] = [];
  @State cinemas: Cinema[] = [];
  @State halls: Hall[] = [];
  @State screenings: ManagedScreening[] = [];
  @State orders: OrderSummary[] = [];
  @State order: Order | undefined = undefined;
  @State page: number = 1;
  @State total: number = 0;
  @State currentCinema: Cinema | undefined = undefined;
  @State draft: Draft = new Draft();
  @State movieChoices: ManagedMovie[] = [];
  @State cinemaChoices: Cinema[] = [];
  @State hallChoices: Hall[] = [];
  @State loadingHalls: boolean = false;
  private hallRequest: number = 0;
  @State orderFilter: string = '';
  @State from: string = today();
  @State to: string = today();
  @State statsCinema: string = '';
  @State stats: Statistics | undefined = undefined;

  private async run(task: () => Promise<void>): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.message = '';
    try {
      await task();
    } catch (err) {
      this.showFailure(err as ApiError);
    } finally {
      this.busy = false;
    }
  }

  private showFailure(error: ApiError): void {
    if (error.status === 401 || error.status === 403) {
      this.onSessionEnd(error.message);
    } else {
      this.message = error.message || '请求失败，请重试';
    }
  }

  private setPage<T>(data: Page<T>): T[] {
    this.page = data.page;
    this.total = data.total;
    return data.items;
  }

  private async load(section: AdminView, page: number = 1): Promise<void> {
    switch (section) {
      case 'movies': this.movies = this.setPage(await this.api.adminMovies(page)); break;
      case 'cinemas': this.cinemas = this.setPage(await this.api.adminCinemas(page)); break;
      case 'screenings': this.screenings = this.setPage(await this.api.adminScreenings(page)); break;
      case 'orders': this.orders = this.setPage(await this.api.adminOrders(page, this.orderFilter)); break;
      case 'halls':
        if (this.currentCinema) { this.halls = await this.api.adminHalls(this.currentCinema.cinemaId); }
        break;
      case 'statistics':
        this.view = 'statistics';
        this.stats = undefined;
        this.cinemaChoices = await allPages<Cinema>((p: number) => this.api.adminCinemas(p));
        this.stats = await this.api.statistics(this.from, this.to, this.statsCinema);
        break;
    }
    this.view = section;
  }

  private go(section: AdminView, page: number = 1): void {
    this.run(async () => await this.load(section, page));
  }

  private back(): void {
    this.message = '';
    this.view = adminParent(this.view);
  }

  private movieForm(m?: ManagedMovie): void {
    const d = new Draft();
    if (m) {
      d.id = m.movieId; d.version = m.version; d.title = m.title; d.posterUrl = m.posterUrl;
      d.duration = String(m.duration); d.genre = m.genre; d.rating = m.rating; d.releaseDate = m.releaseDate;
      d.director = m.director; d.actors = m.actors; d.synopsis = m.synopsis; d.status = m.status;
    }
    this.draft = d;
    this.message = '';
    this.view = 'movieForm';
  }
  private cinemaForm(c?: Cinema): void {
    const d = new Draft();
    if (c) {
      d.id = c.cinemaId; d.version = c.version; d.name = c.name; d.address = c.address;
      d.phone = c.phone; d.city = c.city;
    }
    this.draft = d;
    this.message = '';
    this.view = 'cinemaForm';
  }
  private hallForm(h?: Hall): void {
    const d = new Draft();
    if (h) {
      d.id = h.hallId; d.version = h.version; d.name = h.name; d.layout = h.seatLayout.join('\n');
    }
    this.draft = d;
    this.message = '';
    this.view = 'hallForm';
  }

  private screeningForm(item?: ManagedScreening): void {
    this.run(async () => {
      if (item && !item.version) { throw new Error('请先同步后端场次版本字段，再刷新列表'); }
      this.movieChoices = await allPages<ManagedMovie>((p: number) => this.api.adminMovies(p));
      this.movieChoices = this.movieChoices.filter((m: ManagedMovie) => m.status !== 'Offline' || m.movieId === item?.movieId);
      this.cinemaChoices = await allPages<Cinema>((p: number) => this.api.adminCinemas(p));
      const d = new Draft();
      if (item) {
        d.id = item.screeningId; d.version = item.version; d.movieId = item.movieId;
        d.cinemaId = item.cinemaId; d.hallId = item.hallId; d.startTime = clockText(item.startTime);
        d.price = item.basePrice; d.language = item.language; d.screenType = item.screenType;
      } else {
        d.cinemaId = this.cinemaChoices[0]?.cinemaId ?? '';
      }
      this.hallChoices = d.cinemaId ? await this.api.adminHalls(d.cinemaId) : [];
      if (!item) { d.hallId = this.hallChoices[0]?.hallId ?? ''; }
      this.draft = d;
      this.view = 'screeningForm';
    });
  }

  private async selectCinema(cinemaId: string): Promise<void> {
    const request = ++this.hallRequest;
    this.draft.cinemaId = cinemaId;
    this.draft.hallId = '';
    this.hallChoices = [];
    this.loadingHalls = true;
    this.message = '';
    try {
      const halls = await this.api.adminHalls(cinemaId);
      if (request !== this.hallRequest) { return; }
      this.hallChoices = halls;
      this.draft.hallId = halls[0]?.hallId ?? '';
    } catch (err) {
      if (request === this.hallRequest) { this.showFailure(err as ApiError); }
    } finally {
      if (request === this.hallRequest) { this.loadingHalls = false; }
    }
  }

  private save(): void {
    this.run(async () => {
      const d = this.draft;
      const list = adminParent(this.view);
      switch (this.view) {
        case 'movieForm':
          if (!/^\d+$/.test(d.duration)) { throw new Error('请填写整数片长'); }
          const movie: MovieFields = { title: d.title.trim(), posterUrl: d.posterUrl.trim(), duration: Number(d.duration),
            genre: d.genre.trim(), rating: d.rating.trim(), releaseDate: d.releaseDate.trim(), director: d.director.trim(),
            actors: d.actors.trim(), synopsis: d.synopsis.trim(), status: d.status, version: d.version };
          await this.api.save('movies', d.id, movie);
          break;
        case 'cinemaForm':
          const cinema: CinemaFields = { name: d.name.trim(), address: d.address.trim(), phone: d.phone.trim(),
            city: d.city.trim(), version: d.version };
          await this.api.save('cinemas', d.id, cinema);
          break;
        case 'hallForm':
          if (!this.currentCinema) { return; }
          const rows = d.layout.trim().split('\n').map((row: string) => row.trim());
          if (rows.some((row: string) => !/^[NVC_]+$/.test(row) || row.length !== rows[0].length)) {
            throw new Error('每排宽度须一致，只能填写 N、V、C 或 _');
          }
          const hall: HallFields = { cinemaId: Number(this.currentCinema.cinemaId), name: d.name.trim(),
            seatLayout: rows, version: d.version };
          await this.api.save('halls', d.id, hall);
          break;
        case 'screeningForm':
          if (!d.movieId) { throw new Error('请选择要排片的影片'); }
          if (!this.hallChoices.some((h: Hall) => h.hallId === d.hallId && h.cinemaId === d.cinemaId)) {
            throw new Error('请选择当前影院的影厅');
          }
          if (!/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})?$/.test(d.startTime.trim())) {
            throw new Error('开场时间格式为 YYYY-MM-DD HH:mm');
          }
          const time = d.startTime.trim().replace(' ', 'T');
          const screening: ScreeningFields = { movieId: d.movieId, cinemaId: d.cinemaId, hallId: d.hallId,
            startTime: time + (time.length === 16 ? ':00' : '') + '+08:00', basePrice: d.price.trim(),
            language: d.language.trim(), screenType: d.screenType, version: d.version };
          await this.api.save('screenings', d.id, screening);
          break;
        default: return;
      }
      this.view = list;
      await this.load(list, d.id ? this.page : 1);
      this.message = '已保存';
    });
  }

  private confirmScreening(item: ManagedScreening, remove: boolean): void {
    this.getUIContext().showAlertDialog({
      title: remove ? '删除场次？' : '停止售票？',
      message: item.movieTitle + '\n' + item.cinemaName + ' · ' + item.hallName + '\n' + clockText(item.startTime),
      primaryButton: { value: '返回', action: () => {} },
      secondaryButton: { value: remove ? '确认删除' : '确认停售', action: () => {
        this.run(async () => {
          if (remove) { await this.api.deleteScreening(item.screeningId); }
          else if (item.version) { await this.api.stopScreening(item.screeningId, item.version); }
          else { throw new Error('请先同步后端场次版本字段，再刷新列表'); }
          await this.load('screenings', remove && this.screenings.length === 1 ? Math.max(1, this.page - 1) : this.page);
        });
      } }
    });
  }

  private title(): string {
    switch (this.view) {
      case 'home': return '影院工作台';
      case 'movies': return '影片管理';
      case 'cinemas': return '影院与影厅';
      case 'halls': return this.currentCinema?.name ?? '影厅管理';
      case 'screenings': return '排片管理';
      case 'orders': return '订单查询';
      case 'statistics': return '票房统计';
      case 'ticket': return '订单详情';
      case 'movieForm': return this.draft.id ? '编辑影片' : '新增影片';
      case 'cinemaForm': return this.draft.id ? '编辑影院' : '新增影院';
      case 'hallForm': return this.draft.id ? '编辑影厅' : '新增影厅';
      case 'screeningForm': return this.draft.id ? '编辑场次' : '新增场次';
    }
  }
  @Styles private card() {
    .width('100%').padding(16).backgroundColor(WHITE).borderRadius(14)
  }
  @Builder
  action(label: string, fn: () => void) {
    Button(label, { type: ButtonType.Normal }).height(38).fontSize(14)
      .fontColor(BLUE).backgroundColor('#E8F1FF').borderRadius(9).enabled(!this.busy).onClick(fn)
  }
  @Builder
  heading(value: string) {
    Text(value).fontWeight(FontWeight.Bold).fontSize(18).fontColor(NAVY)
  }
  @Builder
  note(value: string) {
    Text(value).fontColor(GRAY).fontSize(14)
  }
  @Builder
  field(label: string, value: string, change: (text: string) => void, hint: string = '') {
    Column({ space: 5 }) {
      Text(label).fontSize(14).fontColor(NAVY)
      TextInput({ text: value, placeholder: hint }).backgroundColor('#F0F4F8').onChange(change)
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
  @Builder
  picker(label: string, options: SelectOption[], index: number, choose: (index: number) => void) {
    Column({ space: 5 }) {
      Text(label).fontSize(14).fontColor(NAVY)
      if (options.length > 0) {
        Select(options).selected(index).value(index >= 0 && index < options.length ? options[index].value : '请选择')
          .width('100%').onSelect((i: number) => choose(i))
      } else {
        this.note('暂无可选项')
      }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
  @Builder
  moduleLink(label: string, target: AdminView, description: string) {
    Row({ space: 10 }) {
      Column({ space: 6 }) {
        this.heading(label)
        this.note(description)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text('›').fontSize(26).fontColor(BLUE)
    }.card().onClick(() => this.go(target))
  }
  @Builder
  home() {
    Column({ space: 8 }) {
      Text(this.nickname).fontSize(25).fontColor(WHITE).fontWeight(FontWeight.Bold)
      Text('影院管理人员').fontSize(14).fontColor('#D4E3F8')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(20).backgroundColor('#183655').borderRadius(14)
    this.moduleLink('排片管理', 'screenings', '安排场次、调价与停售')
    this.moduleLink('影片管理', 'movies', '维护影片资料与上映状态')
    this.moduleLink('影院与影厅', 'cinemas', '维护影院、影厅与座位布局')
    this.moduleLink('订单查询', 'orders', '按状态查票，查看座位明细')
    this.moduleLink('票房统计', 'statistics', '按日期与影院查看销售和退票')
  }
  @Builder
  listActions(newLabel: string, add: () => void) {
    Row({ space: 8 }) {
      this.action(newLabel, add)
      this.action('刷新', () => this.go(this.view, this.page))
    }
  }
  @Builder
  pager() {
    Row({ space: 10 }) {
      if (this.page > 1) { this.action('上一页', () => this.go(this.view, this.page - 1)) }
      Text('第 ' + this.page + ' 页 · 共 ' + this.total + ' 条').fontSize(13).fontColor(GRAY)
      if (this.page * ADMIN_PAGE_SIZE < this.total) { this.action('下一页', () => this.go(this.view, this.page + 1)) }
    }.width('100%').justifyContent(FlexAlign.Center)
  }
  @Builder
  movieList() {
    this.listActions('新增影片', () => this.movieForm())
    ForEach(this.movies, (m: ManagedMovie) => {
      Row({ space: 8 }) {
        Column({ space: 7 }) {
          this.heading(m.title)
          this.note(movieStatus(m.status) + ' · ' + m.genre + ' · ' + m.duration + ' 分钟')
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.action('编辑', () => this.movieForm(m))
      }.card()
    }, (m: ManagedMovie) => m.movieId + '-' + m.version)
    this.pager()
  }
  @Builder
  cinemaList() {
    this.listActions('新增影院', () => this.cinemaForm())
    ForEach(this.cinemas, (c: Cinema) => {
      Column({ space: 8 }) {
        this.heading(c.name)
        this.note(c.city + ' · ' + c.address)
        this.note(c.phone)
        Row({ space: 8 }) {
          this.action('管理影厅', () => {
            this.currentCinema = c;
            this.go('halls');
          })
          this.action('编辑影院', () => this.cinemaForm(c))
        }
      }.card().alignItems(HorizontalAlign.Start)
    }, (c: Cinema) => c.cinemaId + '-' + c.version)
    this.pager()
  }
  @Builder
  hallList() {
    this.listActions('新增影厅', () => this.hallForm())
    if (!this.halls.length) { this.note('该影院暂无影厅') }
    ForEach(this.halls, (h: Hall) => {
      Column({ space: 8 }) {
        this.heading(h.name)
        this.note(h.seatLayout.length + ' 排 · ' + h.seatLayout.join('').replace(/_/g, '').length + ' 个座位')
        this.action('编辑影厅', () => this.hallForm(h))
      }.card().alignItems(HorizontalAlign.Start)
    }, (h: Hall) => h.hallId + '-' + h.version)
  }
  @Builder
  screeningList() {
    this.listActions('新增场次', () => this.screeningForm())
    ForEach(this.screenings, (item: ManagedScreening) => {
      Column({ space: 8 }) {
        this.heading(item.movieTitle)
        Text(clockText(item.startTime)).fontSize(16).fontColor(BLUE)
        this.note(item.cinemaName + ' · ' + item.hallName)
        this.note(item.language + ' · ' + item.screenType + ' · ¥' + item.basePrice +
          (item.status === 'Open' ? ' · 在售' : ' · 已停售'))
        Row({ space: 6 }) {
          this.action('编辑', () => this.screeningForm(item))
          if (item.status === 'Open') { this.action('停售', () => this.confirmScreening(item, false)) }
          this.action('删除', () => this.confirmScreening(item, true))
        }
      }.card().alignItems(HorizontalAlign.Start)
    }, (item: ManagedScreening) => item.screeningId + '-' + item.version + '-' + item.status)
    this.pager()
  }

  @Builder
  movieFields() {
    this.field('片名', this.draft.title, (v: string) => this.draft.title = v)
    this.field('海报地址', this.draft.posterUrl, (v: string) => this.draft.posterUrl = v, 'https://… 或 /posters/…')
    this.field('片长（分钟）', this.draft.duration, (v: string) => this.draft.duration = v, '60–300')
    this.field('类型', this.draft.genre, (v: string) => this.draft.genre = v)
    this.field('评分', this.draft.rating, (v: string) => this.draft.rating = v, '0.0–10.0')
    this.field('上映日期', this.draft.releaseDate, (v: string) => this.draft.releaseDate = v, 'YYYY-MM-DD')
    this.field('导演', this.draft.director, (v: string) => this.draft.director = v)
    this.field('主演', this.draft.actors, (v: string) => this.draft.actors = v)
    this.field('简介', this.draft.synopsis, (v: string) => this.draft.synopsis = v)
    this.picker('上映状态', [{ value: '待上映' }, { value: '上映中' }, { value: '已下架' }],
      ['Coming', 'OnShow', 'Offline'].indexOf(this.draft.status),
      (i: number) => this.draft.status = ['Coming', 'OnShow', 'Offline'][i])
  }
  @Builder
  cinemaFields() {
    this.field('影院名称', this.draft.name, (v: string) => this.draft.name = v)
    this.field('城市', this.draft.city, (v: string) => this.draft.city = v)
    this.field('地址', this.draft.address, (v: string) => this.draft.address = v)
    this.field('联系电话', this.draft.phone, (v: string) => this.draft.phone = v)
  }
  @Builder
  hallFields() {
    this.note(this.currentCinema?.name ?? '')
    this.field('影厅名称', this.draft.name, (v: string) => this.draft.name = v)
    this.heading('座位布局')
    this.note('每行填写一排，宽度一致。N 普通座，V VIP 座，C 情侣座，_ 过道。')
    TextArea({ text: this.draft.layout, placeholder: 'NN_NN\nVV_VV' }).height(140)
      .onChange((v: string) => this.draft.layout = v)
  }
  @Builder
  screeningFields() {
    Text('影片').fontColor(NAVY)
    Select(this.movieChoices.map((m: ManagedMovie): SelectOption => ({ value: m.title })))
      .selected(this.movieChoices.findIndex((m: ManagedMovie) => m.movieId === this.draft.movieId))
      .value(this.movieChoices.find((m: ManagedMovie) => m.movieId === this.draft.movieId)?.title ?? '请选择影片')
      .width('100%').onSelect((i: number) => { this.draft.movieId = this.movieChoices[i].movieId; })
    Text('影院').fontColor(NAVY)
    Select(this.cinemaChoices.map((c: Cinema): SelectOption => ({ value: c.name })))
      .selected(this.cinemaChoices.findIndex((c: Cinema) => c.cinemaId === this.draft.cinemaId))
      .value(this.cinemaChoices.find((c: Cinema) => c.cinemaId === this.draft.cinemaId)?.name ?? '请选择影院')
      .width('100%').onSelect((i: number) => this.selectCinema(this.cinemaChoices[i].cinemaId))
    Text('影厅').fontColor(NAVY)
    if (this.hallChoices.length > 0) {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.hallChoices, (h: Hall) => {
          Button(h.name).margin({ right: 8, bottom: 6 })
            .backgroundColor(this.draft.hallId === h.hallId ? BLUE : '#E8F1FF')
            .fontColor(this.draft.hallId === h.hallId ? WHITE : NAVY)
            .onClick(() => { this.draft.hallId = h.hallId; })
        }, (h: Hall) => h.hallId + '-' + h.version)
      }
    } else if (this.loadingHalls) {
      this.note('正在加载该影院的影厅…')
    } else {
      this.note('当前没有可选影厅，可重选影院或前往「影院与影厅」添加。')
    }
    this.field('开场时间（未来的北京时间）', this.draft.startTime, (v: string) => this.draft.startTime = v, 'YYYY-MM-DD HH:mm')
    this.field('普通座票价（元）', this.draft.price, (v: string) => this.draft.price = v)
    this.field('语言', this.draft.language, (v: string) => this.draft.language = v)
    this.picker('放映制式', [{ value: '2D' }, { value: '3D' }, { value: 'IMAX' }],
      ['2D','3D','IMAX'].indexOf(this.draft.screenType),
      (i: number) => this.draft.screenType = ['2D','3D','IMAX'][i])
  }
  @Builder
  form() {
    Column({ space: 14 }) {
      if (this.view === 'movieForm') { this.movieFields() }
      else if (this.view === 'cinemaForm') { this.cinemaFields() }
      else if (this.view === 'hallForm') { this.hallFields() }
      else { this.screeningFields() }
      Button('保存').width('100%').backgroundColor(BLUE)
        .enabled(!this.busy && (this.view !== 'screeningForm' || (!!this.draft.movieId && !!this.draft.hallId)))
        .onClick(() => this.save())
    }.card().alignItems(HorizontalAlign.Start)
  }

  @Builder
  orderList() {
    this.picker('筛选订单', this.statuses.map((s: string): SelectOption => ({ value: orderStatus(s) })),
      this.statuses.indexOf(this.orderFilter), (i: number) => this.run(async () => {
        const status = this.statuses[i];
        this.orders = this.setPage(await this.api.adminOrders(1, status));
        this.orderFilter = status;
      }))
    this.action('刷新', () => this.go('orders', this.page))
    ForEach(this.orders, (o: OrderSummary) => {
      Column({ space: 7 }) {
        this.note('订单 ' + o.orderId + ' · ' + orderStatus(o.status))
        this.heading(o.movieTitle)
        this.note(o.cinemaName + ' · ' + o.hallName + ' · ¥' + o.totalAmount)
        this.action('查看详情', () => this.run(async () => {
          this.order = await this.api.adminOrder(o.orderId);
          this.view = 'ticket';
        }))
      }.card().alignItems(HorizontalAlign.Start)
    }, (o: OrderSummary) => o.orderId + '-' + o.status)
    this.pager()
  }
  private statuses: string[] = ['', 'Pending', 'Paid', 'Cancelled', 'Expired', 'Refunded'];
  @Builder
  ticket(o: Order) {
    Column({ space: 10 }) {
      this.note('订单 ' + o.orderId + ' · ' + orderStatus(o.status))
      this.heading(o.movieTitle)
      this.note(o.cinemaName + ' · ' + o.hallName)
      this.note(clockText(o.screeningStart))
      ForEach(o.seats, (s: PricedSeat) => {
        Text(s.row + ' 排 ' + s.col + ' 座　¥' + s.unitPrice).fontColor(NAVY)
      }, (s: PricedSeat) => s.row + '-' + s.col)
      this.heading('合计 ¥' + o.totalAmount)
    }.card().alignItems(HorizontalAlign.Start)
  }
  @Builder
  metrics(data: Statistics) {
    Column({ space: 9 }) {
      this.note('净票房（元）')
      Text('¥' + data.netAmount).fontSize(32).fontWeight(FontWeight.Bold).fontColor(BLUE)
      this.note('销售额 ¥' + data.salesAmount + '　退款额 ¥' + data.refundAmount)
      Divider()
      this.note('场次 ' + data.screeningCount + '　订单 ' + data.orderCount)
      this.note('售票 ' + data.ticketCount + ' 张　退票 ' + data.refundTicketCount + ' 张')
    }.card().alignItems(HorizontalAlign.Start)
  }
  @Builder
  statistics() {
    Column({ space: 12 }) {
      this.field('开始日期', this.from, (v: string) => { this.from = v; this.stats = undefined; }, 'YYYY-MM-DD')
      this.field('结束日期', this.to, (v: string) => { this.to = v; this.stats = undefined; }, 'YYYY-MM-DD')
      this.picker('影院', this.statsOptions(),
        this.cinemaChoices.findIndex((c: Cinema) => c.cinemaId === this.statsCinema) + 1,
        (i: number) => { this.statsCinema = i === 0 ? '' : this.cinemaChoices[i - 1].cinemaId; this.stats = undefined; })
      this.action('查询统计', () => this.run(async () => {
        if (!this.from.trim() || !this.to.trim()) { throw new Error('请填写开始和结束日期'); }
        this.stats = await this.api.statistics(this.from.trim(), this.to.trim(), this.statsCinema);
      }))
    }.card()
    if (this.stats) { this.metrics(this.stats) }
  }
  private statsOptions(): SelectOption[] {
    const all: SelectOption[] = [{ value: '全部影院' }];
    return all.concat(this.cinemaChoices.map((c: Cinema): SelectOption => ({ value: c.name })));
  }
  build() {
    Column() {
      Row({ space: 12 }) {
        if (this.view !== 'home') { this.action('返回', () => this.back()) }
        Text(this.title()).layoutWeight(1).fontSize(23).fontWeight(FontWeight.Bold).fontColor(NAVY)
        if (this.view === 'home') {
          this.action('退出', () => this.run(async () => {
            await this.api.logout();
            this.onSessionEnd('');
          }))
        }
      }.width('100%').padding(16).backgroundColor(WHITE)
      if (this.busy) { Text('正在加载…').fontSize(13).padding(6).fontColor(GRAY) }
      if (this.message) { Text(this.message).width('100%').padding(10).backgroundColor('#FFF2D9').fontColor('#704111') }
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.view === 'home') { this.home() }
          else if (this.view === 'movies') { this.movieList() }
          else if (this.view === 'cinemas') { this.cinemaList() }
          else if (this.view === 'halls') { this.hallList() }
          else if (this.view === 'screenings') { this.screeningList() }
          else if (this.view === 'orders') { this.orderList() }
          else if (this.view === 'ticket' && this.order) { this.ticket(this.order) }
          else if (this.view === 'statistics') { this.statistics() }
          else { this.form() }
        }.width('100%').constraintSize({ maxWidth: 720 }).padding(16).alignItems(HorizontalAlign.Start)
          .enabled(!this.busy)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor('#EFF4FA')
  }
  private scroller: Scroller = new Scroller();
  private viewChanged(): void {
    if (this.view !== 'screeningForm') {
      this.hallRequest++;
      this.loadingHalls = false;
    }
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.message = '';
  }
}
