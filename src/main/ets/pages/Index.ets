import { AdminApi } from '../network/AdminApi';
import { AdminDesk, AdminView, adminParent } from './AdminDesk';
import {
  ApiError, Movie, Screening, Seat, SeatMap, SeatPosition, PricedSeat, OrderInput, Order, OrderSummary, User
} from '../network/MovieApi';

type Screen = 'catalog' | 'movie' | 'seats' | 'account' | 'order' | 'login' | 'admin';

interface PendingSubmission {
  key: string;
  body: OrderInput;
}

// 预览器中的系统 UUID 接口是模拟实现。幂等键只用于区分同一用户的下单请求。
function createOrderKey(): string {
  let key = 'order-' + Date.now().toString(36);
  for (let i = 0; i < 3; i++) {
    const word = Math.floor(Math.random() * 0x100000000);
    key += '-' + word.toString(36);
  }
  return key;
}

const PRIMARY = '#075AC7';
const INK = '#172842';
const MUTED = '#52637B';
const PAPER = '#EFF4FA';

@Entry
@Component
struct Index {
  private api: AdminApi = new AdminApi();
  @State adminView: AdminView = 'home';
  private loginReturn: Screen = 'account';
  private orderReturn: Screen = 'account';
  private pendingSubmission?: PendingSubmission;

  @State screen: Screen = 'catalog';
  @State busy: boolean = false;
  @State error: string = '';
  @State movies: Movie[] = [];
  @State cataloguePage: number = 1;
  @State moreMovies: boolean = false;
  @State query: string = '';
  @State currentMovie: Movie | undefined = undefined;
  @State screenings: Screening[] = [];
  @State screeningsPage: number = 1;
  @State moreScreenings: boolean = false;
  @State seatMap: SeatMap | undefined = undefined;
  @State seatRows: (Seat | null)[][] = [];
  @State selectedSeats: Seat[] = [];
  @State currentUser: User | undefined = undefined;
  @State orders: OrderSummary[] = [];
  @State ordersPage: number = 1;
  @State moreOrders: boolean = false;
  @State currentOrder: Order | undefined = undefined;
  @State registering: boolean = false;
  @State phone: string = '';
  @State password: string = '';
  @State nickname: string = '';

  aboutToAppear(): void {
    this.loadMovies(1);
  }

  private async run(action: () => Promise<void>): Promise<void> {
    if (this.busy) {
      return;
    }
    this.error = '';
    this.busy = true;
    try {
      await action();
    } catch (error) {
      const failure = error as ApiError;
      this.error = failure.message || '操作失败，请重试';
      if (failure.status === 401 && this.currentUser) {
        this.clearSession();
        this.showLogin(this.screen === 'seats' ? 'seats' : 'account');
      }
    } finally {
      this.busy = false;
    }
  }

  private show(screen: Screen): void {
    this.screen = screen;
    this.error = '';
  }

  private loadMovies(page: number): void {
    this.run(async () => {
      const result = await this.api.movies(page);
      this.cataloguePage = result.page;
      this.moreMovies = result.page * result.pageSize < result.total;
      this.movies = page === 1 ? result.items : this.movies.concat(result.items);
    });
  }

  private async fetchScreenings(movieId: string, page: number): Promise<void> {
    const result = await this.api.screenings(movieId, page);
    this.screeningsPage = result.page;
    this.moreScreenings = result.page * result.pageSize < result.total;
    this.screenings = page === 1 ? result.items : this.screenings.concat(result.items);
  }

  private openMovie(movieId: string): void {
    this.run(async () => {
      const movie = await this.api.movie(movieId);
      await this.fetchScreenings(movieId, 1);
      this.currentMovie = movie;
      this.show('movie');
    });
  }

  private async fetchSeats(screeningId: string): Promise<void> {
    const map = await this.api.seats(screeningId);
    const seats = new Map<string, Seat>();
    map.seats.forEach((seat: Seat) => seats.set(this.seatKey(seat), seat));
    this.seatRows = map.rows.map((row: string, rowIndex: number): (Seat | null)[] =>
      row.split('').map((_: string, columnIndex: number): Seat | null =>
        seats.get(`${rowIndex + 1}-${columnIndex + 1}`) ?? null));
    this.seatMap = map;
    this.selectedSeats = [];
    this.pendingSubmission = undefined;
  }

  private openSeats(screeningId: string): void {
    this.run(async () => {
      await this.fetchSeats(screeningId);
      this.show('seats');
    });
  }

  private seatKey(seat: SeatPosition): string {
    return `${seat.row}-${seat.col}`;
  }

  private seatSelected(seat: Seat): boolean {
    return this.selectedSeats.some((item: Seat) => this.seatKey(item) === this.seatKey(seat));
  }

  private toggleSeat(seat: Seat): void {
    if (this.busy || seat.status !== 'Available') {
      return;
    }
    if (this.seatSelected(seat)) {
      this.selectedSeats = this.selectedSeats.filter((item: Seat) => this.seatKey(item) !== this.seatKey(seat));
    } else if (this.selectedSeats.length < 6) {
      this.selectedSeats = this.selectedSeats.concat(seat);
    } else {
      this.error = '每笔订单最多选择 6 个座位';
      return;
    }
    this.error = '';
    this.pendingSubmission = undefined;
  }

  private submitOrder(): void {
    const map = this.seatMap;
    if (!map || !this.selectedSeats.length || this.busy) {
      return;
    }
    if (!this.currentUser) {
      this.showLogin('seats');
      return;
    }
    let submission = this.pendingSubmission;
    if (!submission) {
      const seats = this.selectedSeats.map((seat: Seat): SeatPosition => ({ row: seat.row, col: seat.col }));
      submission = {
        key: createOrderKey(),
        body: { screeningId: map.screening.screeningId, priceVersion: map.priceVersion, seats }
      };
      this.pendingSubmission = submission;
    }
    const request = submission;
    this.run(async () => {
      try {
        const result = await this.api.createOrder(request.body, request.key);
        this.pendingSubmission = undefined;
        this.currentOrder = result;
        this.orderReturn = 'movie';
        this.show('order');
      } catch (error) {
        const failure = error as ApiError;
        if (failure.code === 'PRICE_CHANGED' || failure.code === 'SEAT_CONFLICT') {
          await this.fetchSeats(map.screening.screeningId);
        }
        throw failure;
      }
    });
  }

  private showLogin(returnTo: Screen): void {
    this.loginReturn = returnTo;
    this.registering = false;
    this.password = '';
    this.screen = 'login';
  }

  private submitLogin(): void {
    this.run(async () => {
      const phone = this.phone.trim();
      const password = this.password;
      if (this.registering) {
        await this.api.register(phone, password, this.nickname.trim());
        this.registering = false;
        this.password = '';
        this.error = '注册成功，请使用刚才的密码登录';
        return;
      }
      const result = await this.api.login(phone, password);
      this.currentUser = result.user;
      this.password = '';
      this.nickname = '';
      if (result.user.role === 'Admin') {
        this.adminView = 'home';
        this.show('admin');
        return;
      }
      this.show(this.loginReturn);
      if (this.screen === 'account') {
        await this.fetchOrders(1);
      }
    });
  }

  private clearSession(): void {
    this.api.clearSession();
    this.currentUser = undefined;
    this.currentOrder = undefined;
    this.orders = [];
    this.moreOrders = false;
    this.pendingSubmission = undefined;
    this.password = '';
  }

  private async fetchOrders(page: number): Promise<void> {
    const result = await this.api.orders(page);
    this.ordersPage = result.page;
    this.moreOrders = result.page * result.pageSize < result.total;
    this.orders = page === 1 ? result.items : this.orders.concat(result.items);
  }

  private openAccount(): void {
    this.show('account');
    if (this.currentUser) {
      this.run(async () => await this.fetchOrders(1));
    }
  }

  private openOrder(orderId: string): void {
    this.run(async () => {
      this.currentOrder = await this.api.order(orderId);
      this.orderReturn = 'account';
      this.show('order');
    });
  }

  private changeOrder(action: 'pay' | 'cancel' | 'refund'): void {
    const order = this.currentOrder;
    if (order) {
      this.run(async () => {
        try {
          this.currentOrder = await this.api.changeOrder(order.orderId, action);
        } catch (error) {
          const failure = error as ApiError;
          if (failure.code === 'ORDER_EXPIRED' || failure.code === 'INVALID_STATE') {
            this.currentOrder = await this.api.order(order.orderId);
          }
          throw failure;
        }
      });
    }
  }

  private back(): void {
    if (this.screen === 'order') {
      if (this.orderReturn === 'account') {
        this.openAccount();
      } else {
        this.show(this.orderReturn);
      }
    } else if (this.screen === 'login') {
      this.password = '';
      this.show(this.loginReturn);
    } else {
      this.show(this.screen === 'seats' ? 'movie' : 'catalog');
    }
  }

  onBackPress(): boolean {
    if (this.busy) {
      return true;
    }
    if (this.screen === 'admin') {
      if (this.adminView === 'home') { return false; }
      this.adminView = adminParent(this.adminView);
      return true;
    }
    if (this.screen === 'catalog') {
      return false;
    }
    this.back();
    return true;
  }

  private screenTitle(): string {
    switch (this.screen) {
      case 'catalog': return '星海影城';
      case 'admin': return '影院工作台';
      case 'movie': return '影片与场次';
      case 'seats': return '选择座位';
      case 'account': return '我的';
      case 'order': return '订单详情';
      case 'login': return this.registering ? '注册账号' : '登录星海影城';
    }
  }

  private showTime(value: string): string {
    return value.replace('T', ' ').replace('+08:00', '').slice(0, 16);
  }

  private displayStatus(status: string): string {
    switch (status) {
      case 'Pending': return '待支付';
      case 'Paid': return '已出票';
      case 'Cancelled': return '已取消';
      case 'Expired': return '已超时';
      case 'Refunded': return '已退票';
      default: return status;
    }
  }

  private matchingMovies(): Movie[] {
    const keyword = this.query.trim().toLowerCase();
    return this.movies.filter((movie: Movie) => movie.title.toLowerCase().includes(keyword));
  }

  private selectedTotal(): string {
    const cents = this.selectedSeats.reduce((total: number, seat: Seat) =>
      total + Math.round(Number(seat.unitPrice) * 100), 0);
    return (cents / 100).toFixed(2);
  }

  @Builder
  smallButton(label: string, action: () => void) {
    Button(label, { type: ButtonType.Normal })
      .fontSize(14)
      .fontColor(PRIMARY)
      .backgroundColor('#DBE9FD')
      .borderRadius(10)
      .padding({ left: 14, right: 14 })
      .height(38)
      .enabled(!this.busy)
      .onClick(action)
  }

  @Builder
  catalog() {
    Search({ value: this.query, placeholder: '搜索已加载的影片' })
      .onChange((value: string) => this.query = value)
    Row({ space: 12 }) {
      Text('影片').fontSize(22).fontColor(INK).fontWeight(FontWeight.Bold).layoutWeight(1)
      this.smallButton('刷新', () => this.loadMovies(1))
    }.width('100%')
    if (this.matchingMovies().length === 0 && !this.busy) {
      Text(this.query.trim() ? '没有匹配的影片' : '暂无影片').fontColor(MUTED)
    }
    ForEach(this.matchingMovies(), (movie: Movie) => {
      Row({ space: 14 }) {
        if (movie.posterUrl.startsWith('https://') || movie.posterUrl.startsWith('http://')) {
          Image(movie.posterUrl).width(62).height(88).objectFit(ImageFit.Cover).borderRadius(8)
        } else {
          Text(movie.genre).width(62).height(88).textAlign(TextAlign.Center)
            .fontColor(PRIMARY).backgroundColor('#DBE9FD').borderRadius(8)
        }
        Column({ space: 6 }) {
          Text(movie.title).fontSize(19).fontColor(INK).fontWeight(FontWeight.Medium)
          Text(`${movie.actors} · ${movie.duration} 分钟`).fontSize(13).fontColor(MUTED)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`评分 ${movie.rating} · ${movie.status === 'Coming' ? '即将上映' : '正在热映'}`)
            .fontSize(13).fontColor(PRIMARY)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        this.smallButton('详情', () => this.openMovie(movie.movieId))
      }.width('100%').padding(12).borderRadius(14).backgroundColor(Color.White)
    }, (movie: Movie): string => movie.movieId)
    if (this.moreMovies) {
      this.smallButton('加载更多影片', () => this.loadMovies(this.cataloguePage + 1))
    }
  }

  @Builder
  movieDetail(movie: Movie) {
    Column({ space: 8 }) {
      Text(movie.title).fontSize(28).fontWeight(FontWeight.Bold).fontColor(INK)
      Text(`${movie.genre} · ${movie.duration} 分钟 · ${movie.releaseDate} · 评分 ${movie.rating}`).fontColor(PRIMARY)
      Text(`导演　${movie.director}`).fontColor(MUTED)
      Text(`主演　${movie.actors}`).fontColor(MUTED)
      Text(movie.synopsis).fontColor(INK)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(14).backgroundColor(Color.White)
    Row({ space: 12 }) {
      Text('可售场次').fontSize(22).fontColor(INK).fontWeight(FontWeight.Bold).layoutWeight(1)
      this.smallButton('刷新场次', () => this.run(async () => await this.fetchScreenings(movie.movieId, 1)))
    }.width('100%')
    if (this.screenings.length === 0) {
      Text('暂无可售场次').fontColor(MUTED)
    }
    ForEach(this.screenings, (item: Screening) => {
      Row({ space: 10 }) {
        Column({ space: 6 }) {
          Text(this.showTime(item.startTime)).fontSize(17).fontWeight(FontWeight.Medium).fontColor(INK)
          Text(`${item.cinemaName} · ${item.hallName}`).fontSize(14).fontColor(MUTED)
          Text(`${item.language} · ${item.screenType} · ¥${item.basePrice}起`).fontSize(14).fontColor(MUTED)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        this.smallButton('选座', () => this.openSeats(item.screeningId))
      }.width('100%').padding(14).borderRadius(14).backgroundColor(Color.White)
    }, (item: Screening): string => item.screeningId)
    if (this.moreScreenings) {
      this.smallButton('加载更多场次',
        () => this.run(async () => await this.fetchScreenings(movie.movieId, this.screeningsPage + 1)))
    }
  }

  @Builder
  seatButton(seat: Seat) {
    Button(seat.col.toString(), { type: ButtonType.Normal })
      .width(36).height(36).borderRadius(8).padding(0).fontSize(13)
      .accessibilityText(`${seat.row} 排 ${seat.col} 座 ${seat.unitPrice} 元`)
      .fontColor(this.seatSelected(seat) ? Color.White : INK)
      .backgroundColor(this.seatSelected(seat) ? PRIMARY : seat.status === 'Available' ? '#DBE9FD' : '#D5DAE1')
      .enabled(!this.busy && seat.status === 'Available')
      .onClick(() => this.toggleSeat(seat))
  }

  @Builder
  seating(map: SeatMap) {
    Text(`${map.screening.cinemaName} · ${map.screening.hallName}`).fontSize(21)
      .fontWeight(FontWeight.Medium).fontColor(INK)
    Text(this.showTime(map.screening.startTime)).fontColor(MUTED)
    Row({ space: 10 }) {
      Text('蓝色可选 · 灰色已锁或已售').fontSize(13).fontColor(MUTED).layoutWeight(1)
      this.smallButton('刷新座位', () => this.openSeats(map.screening.screeningId))
    }.width('100%')
    Text('银幕').textAlign(TextAlign.Center).fontColor(PRIMARY).backgroundColor('#DBE9FD')
      .borderRadius(8).width('100%').padding(8)
    Scroll() {
      Column({ space: 7 }) {
        ForEach(this.seatRows, (row: (Seat | null)[], index: number) => {
          Row({ space: 6 }) {
            Text(`${index + 1} 排`).width(36).fontSize(12).fontColor(MUTED)
            ForEach(row, (seat: Seat | null) => {
              if (seat) {
                this.seatButton(seat)
              } else {
                Blank().width(36).height(36)
              }
            }, (seat: Seat | null, column: number): string => seat ? this.seatKey(seat) : `aisle-${column}`)
          }
        }, (row: (Seat | null)[], index: number): string =>
          `${index}:${row.map((seat: Seat | null) => seat ? seat.status + seat.unitPrice : '_').join(',')}`)
      }.alignItems(HorizontalAlign.Start)
    }.scrollable(ScrollDirection.Horizontal).width('100%').padding(10).borderRadius(12).backgroundColor(Color.White)
    ForEach(this.selectedSeats, (seat: Seat) => {
      Text(`${seat.row} 排 ${seat.col} 座　¥${seat.unitPrice}`).fontSize(14).fontColor(INK)
    }, (seat: Seat): string => this.seatKey(seat))
    Button(`确认下单 · ${this.selectedSeats.length} 张 · ¥${this.selectedTotal()}`)
      .width('100%').backgroundColor(PRIMARY)
      .enabled(!this.busy && this.selectedSeats.length > 0)
      .onClick(() => this.submitOrder())
  }

  @Builder
  account() {
    if (this.currentUser) {
      Row({ space: 10 }) {
        Column({ space: 6 }) {
          Text(this.currentUser.nickname).fontSize(22).fontWeight(FontWeight.Bold).fontColor(INK)
          Text(this.currentUser.phone).fontSize(14).fontColor(MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.smallButton('退出', () => this.run(async () => {
          await this.api.logout();
          this.clearSession();
        }))
      }.width('100%').padding(14).borderRadius(14).backgroundColor(Color.White)
      Row({ space: 12 }) {
        Text('我的订单').fontSize(22).fontColor(INK).fontWeight(FontWeight.Bold).layoutWeight(1)
        this.smallButton('刷新', () => this.run(async () => await this.fetchOrders(1)))
      }.width('100%')
      if (this.orders.length === 0 && !this.busy) {
        Text('暂无订单').fontColor(MUTED)
      }
      ForEach(this.orders, (order: OrderSummary) => {
        Row({ space: 10 }) {
          Column({ space: 6 }) {
            Text(order.movieTitle).fontSize(18).fontWeight(FontWeight.Medium).fontColor(INK)
            Text(`${this.showTime(order.screeningStart)} · ${order.cinemaName}`).fontSize(13).fontColor(MUTED)
            Text(`${this.displayStatus(order.status)} · ¥${order.totalAmount}`).fontSize(14).fontColor(PRIMARY)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          this.smallButton('查看', () => this.openOrder(order.orderId))
        }.width('100%').padding(14).borderRadius(14).backgroundColor(Color.White)
      }, (order: OrderSummary): string => order.orderId + order.status)
      if (this.moreOrders) {
        this.smallButton('加载更多订单', () => this.run(async () => await this.fetchOrders(this.ordersPage + 1)))
      }
    } else {
      Text('登录后可以选购电影票和查看订单。').fontSize(16).fontColor(MUTED)
      this.smallButton('登录 / 注册', () => {
        this.error = '';
        this.showLogin('account');
      })
    }
  }

  @Builder
  loginForm() {
    TextInput({ text: this.phone, placeholder: '手机号' })
      .type(InputType.PhoneNumber).maxLength(11).enabled(!this.busy)
      .onChange((value: string) => this.phone = value)
    if (this.registering) {
      TextInput({ text: this.nickname, placeholder: '昵称' })
        .enabled(!this.busy).onChange((value: string) => this.nickname = value)
    }
    TextInput({ text: this.password, placeholder: '密码' })
      .type(InputType.Password).enabled(!this.busy).onChange((value: string) => this.password = value)
    Button(this.registering ? '注册' : '登录').width('100%').backgroundColor(PRIMARY)
      .enabled(!this.busy && this.phone.trim().length === 11 && this.password.length > 0)
      .onClick(() => this.submitLogin())
    this.smallButton(this.registering ? '已有账号，去登录' : '没有账号，去注册', () => {
      this.registering = !this.registering;
      this.error = '';
    })
  }

  @Builder
  orderDetail(order: Order) {
    Column({ space: 9 }) {
      Text(this.displayStatus(order.status)).fontSize(24).fontColor(PRIMARY).fontWeight(FontWeight.Bold)
      Text(order.movieTitle).fontSize(20).fontColor(INK).fontWeight(FontWeight.Medium)
      Text(`${order.cinemaName} · ${order.hallName}`).fontColor(MUTED)
      Text(this.showTime(order.screeningStart)).fontColor(MUTED)
      ForEach(order.seats, (seat: PricedSeat) => {
        Text(`${seat.row} 排 ${seat.col} 座　¥${seat.unitPrice}`).fontColor(INK)
      }, (seat: PricedSeat): string => this.seatKey(seat))
      Text(`应付 ¥${order.totalAmount}`).fontSize(18).fontColor(INK)
      if (order.status === 'Pending') {
        Text(`请在 ${this.showTime(order.payDeadline)} 前付款`).fontColor(MUTED)
      }
      if (order.ticketCode) {
        Text(`取票码 ${order.ticketCode}`).fontSize(20).fontColor(PRIMARY)
      }
    }.width('100%').padding(16).alignItems(HorizontalAlign.Start).borderRadius(14).backgroundColor(Color.White)
    Row({ space: 10 }) {
      this.smallButton('刷新状态', () => this.run(async () => {
        this.currentOrder = await this.api.order(order.orderId);
      }))
      if (order.status === 'Pending') {
        this.smallButton('模拟支付', () => this.changeOrder('pay'))
        this.smallButton('取消订单', () => this.changeOrder('cancel'))
      } else if (order.status === 'Paid') {
        this.smallButton('退票', () => this.changeOrder('refund'))
      }
    }.width('100%')
  }

  build() {
    if (this.screen === 'admin' && this.currentUser?.role === 'Admin') {
      AdminDesk({
        api: this.api, view: $adminView, busy: $busy, nickname: this.currentUser.nickname,
        onSessionEnd: (message: string) => {
          this.clearSession();
          this.show('account');
          if (message) { this.showLogin('account'); this.error = message; }
        }
      })
    } else {
    Column() {
      Row({ space: 12 }) {
        if (this.screen !== 'catalog' && this.screen !== 'account') {
          this.smallButton('返回', () => this.back())
        }
        Text(this.screenTitle()).fontSize(24).fontWeight(FontWeight.Bold).fontColor(INK).layoutWeight(1)
      }.width('100%').padding({ left: 18, right: 18, top: 16, bottom: 12 }).backgroundColor(Color.White)
      if (this.busy) {
        Text('正在请求后端…').fontSize(13).fontColor(MUTED).padding(6)
      }
      Scroll() {
        Column({ space: 14 }) {
          if (this.error) {
            Text(this.error).width('100%').padding(12).borderRadius(8)
              .fontSize(14).fontColor('#822C14').backgroundColor('#FEEDD9')
          }
          if (this.screen === 'catalog') {
            this.catalog()
          } else if (this.screen === 'movie' && this.currentMovie) {
            this.movieDetail(this.currentMovie)
          } else if (this.screen === 'seats' && this.seatMap) {
            this.seating(this.seatMap)
          } else if (this.screen === 'account') {
            this.account()
          } else if (this.screen === 'login') {
            this.loginForm()
          } else if (this.screen === 'order' && this.currentOrder) {
            this.orderDetail(this.currentOrder)
          }
        }.width('100%').constraintSize({ maxWidth: 720 }).alignItems(HorizontalAlign.Start).padding(18)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
      if (this.screen === 'catalog' || this.screen === 'account') {
        Row() {
          this.smallButton('影片', () => this.show('catalog'))
          this.smallButton('我的', () => this.openAccount())
        }.width('100%').justifyContent(FlexAlign.SpaceEvenly).padding(12).backgroundColor(Color.White)
      }
    }.height('100%').width('100%').backgroundColor(PAPER)
    }
  }
}
