using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace EdgeRewards.UI
{
    public static class Typography
    {
        [DllImport("gdi32.dll",CharSet=CharSet.Unicode)]
        private static extern int AddFontResourceEx(string file,uint flags,IntPtr reserved);
        private static readonly System.Drawing.Text.PrivateFontCollection fonts=new System.Drawing.Text.PrivateFontCollection();
        private static FontFamily regular, semibold;
        private static bool loaded;
        public static void Initialize(string folder)
        {
            if(loaded) return;
            foreach(string file in new string[]{"BeVietnamPro-Regular.ttf","BeVietnamPro-SemiBold.ttf"}) {
                string path=System.IO.Path.Combine(folder,file);
                if(!System.IO.File.Exists(path)) continue;
                // TextRenderer/native editors use GDI, while custom cards also use GDI+.
                // Register only in this process so both render the same bundled faces.
                if(AddFontResourceEx(path,0x10,IntPtr.Zero)==0) continue;
                fonts.AddFontFile(path);
            }
            foreach(FontFamily family in fonts.Families) {
                if(family.Name=="Be Vietnam Pro") regular=family;
                if(family.Name=="Be Vietnam Pro SemiBold") semibold=family;
            }
            loaded=regular != null;
        }
        public static Font Create(float size,bool bold)
        {
            if(regular != null) return new Font(bold && semibold != null ? semibold : regular,size,FontStyle.Regular,GraphicsUnit.Point);
            return new Font("Segoe UI Variable Text",size,bold ? FontStyle.Bold : FontStyle.Regular,GraphicsUnit.Point);
        }
    }

    internal static class Shapes
    {
        public static GraphicsPath Round(RectangleF r, float radius)
        {
            var p = new GraphicsPath();
            float d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            if (d < 1) { p.AddRectangle(r); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right-d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right-d, r.Bottom-d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom-d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }
        public static Color Blend(Color a, Color b, float amount)
        {
            return Color.FromArgb((int)(a.R+(b.R-a.R)*amount), (int)(a.G+(b.G-a.G)*amount), (int)(a.B+(b.B-a.B)*amount));
        }
        public static Color Background(Control parent)
        {
            while (parent != null)
            {
                var card = parent as RoundedPanel;
                if (card != null) return card.SurfaceColor;
                if (parent.BackColor.A == 255) return parent.BackColor;
                parent = parent.Parent;
            }
            return Color.FromArgb(16,20,27);
        }
        public static void PaintBackground(Graphics graphics, Control child)
        {
            Point offset=child.Location;
            for(Control parent=child.Parent; parent != null; parent=parent.Parent) {
                if(parent is NumberField || parent is SwitchField) {
                    using(var fill=new SolidBrush(parent.BackColor)) graphics.FillRectangle(fill,child.ClientRectangle);
                    return;
                }
                var card=parent as RoundedPanel;
                if(card != null) {
                    using(var fill=new SolidBrush(card.SurfaceColor)) graphics.FillRectangle(fill,child.ClientRectangle);
                    return;
                }
                var wallpaper=parent as WallpaperPanel;
                if(wallpaper != null) {
                    var state=graphics.Save();
                    graphics.TranslateTransform(-offset.X,-offset.Y);
                    wallpaper.PaintWallpaper(graphics);
                    graphics.Restore(state);
                    return;
                }
                offset.Offset(parent.Location);
            }
            using(var fill=new SolidBrush(Background(child.Parent))) graphics.FillRectangle(fill,child.ClientRectangle);
        }
    }

    public class SurfacePanel : Panel
    {
        public SurfacePanel() { DoubleBuffered=true; SetStyle(ControlStyles.ResizeRedraw,true); BackColor=Color.FromArgb(23,40,68); }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
        protected override void OnLocationChanged(EventArgs e) { base.OnLocationChanged(e); Invalidate(true); }
    }
    public class SurfaceTable : TableLayoutPanel
    {
        public SurfaceTable() { DoubleBuffered=true; SetStyle(ControlStyles.ResizeRedraw,true); BackColor=Color.FromArgb(23,40,68); }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
        protected override void OnLocationChanged(EventArgs e) { base.OnLocationChanged(e); Invalidate(true); }
    }
    public class SurfaceFlow : FlowLayoutPanel
    {
        public SurfaceFlow() { DoubleBuffered=true; SetStyle(ControlStyles.ResizeRedraw,true); BackColor=Color.FromArgb(23,40,68); }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
        protected override void OnLocationChanged(EventArgs e) { base.OnLocationChanged(e); Invalidate(true); }
    }

    public class RoundedPanel : Panel
    {
        private Color surface = Color.FromArgb(33,61,96);
        public Color SurfaceColor { get { return surface; } set { surface=value; Invalidate(true); } }
        public Color BorderColor { get; set; }
        public int CornerRadius { get; set; }
        public RoundedPanel()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
            BackColor=Color.FromArgb(33,61,96);
            BorderColor=Color.FromArgb(66,100,137);
            CornerRadius=20;
        }
        public override Size GetPreferredSize(Size proposedSize)
        {
            if (!AutoSize || Controls.Count != 1) return base.GetPreferredSize(proposedSize);
            // Measure wrapped content at the width available in the table cell.
            // Panel's default measurement uses an unconstrained width and can
            // allocate too little height after a label or button wraps.
            int width = proposedSize.Width > Padding.Horizontal && proposedSize.Width < 100000
                ? proposedSize.Width : Math.Max(Width, Padding.Horizontal + 1);
            Control body = Controls[0];
            Size preferred = body.GetPreferredSize(new Size(Math.Max(1, width-Padding.Horizontal), 0));
            return new Size(width, preferred.Height + Padding.Vertical + body.Margin.Vertical);
        }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
            using(var p=Shapes.Round(new RectangleF(.5f,.5f,Width-1,Height-1), CornerRadius))
            using(var fill=new SolidBrush(surface))
            using(var border=new Pen(BorderColor)) { e.Graphics.FillPath(fill,p); e.Graphics.DrawPath(border,p); }
        }
    }

    public class ActionButton : Button
    {
        private bool hover, down;
        public Color BorderColor { get; set; }
        public int CornerRadius { get; set; }
        public ActionButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            FlatStyle=FlatStyle.Flat;
            FlatAppearance.BorderSize=0;
            BackColor=Color.FromArgb(43,76,116);
            ForeColor=Color.FromArgb(241,246,255);
            BorderColor=Color.FromArgb(73,111,153);
            CornerRadius=16;
            Cursor=Cursors.Hand;
        }
        protected override void OnMouseEnter(EventArgs e) { hover=true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover=false; down=false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { down=true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { down=false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        public override Size GetPreferredSize(Size proposedSize)
        {
            // Buttons render one line; measuring wrapped text makes docked buttons
            // retain an excessive height while their table is being constructed.
            Size text=TextRenderer.MeasureText(Text,Font,Size.Empty,TextFormatFlags.SingleLine);
            return new Size(Math.Max(MinimumSize.Width,text.Width+Padding.Horizontal+8),
                Math.Max(MinimumSize.Height,text.Height+Padding.Vertical+8));
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Shapes.PaintBackground(e.Graphics,this);
            e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
            Color fill=Enabled ? BackColor : Color.FromArgb(37,57,87);
            if(Enabled && hover) fill=Shapes.Blend(fill, Color.White, .07f);
            if(Enabled && down) fill=Shapes.Blend(fill, Color.Black, .12f);
            Color border=Enabled ? BorderColor : Color.FromArgb(61,82,116);
            using(var path=Shapes.Round(new RectangleF(1,1,Width-2,Height-2),CornerRadius))
            using(var brush=new SolidBrush(fill))
            using(var pen=new Pen(Focused && ShowFocusCues ? Color.FromArgb(182,228,242) : border, Focused && ShowFocusCues ? 2 : 1))
            { e.Graphics.FillPath(brush,path); e.Graphics.DrawPath(pen,path); }
            TextRenderer.DrawText(e.Graphics,Text,Font,ClientRectangle,Enabled ? ForeColor : Color.FromArgb(146,169,198),
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.PreserveGraphicsClipping | TextFormatFlags.PreserveGraphicsTranslateTransform);
        }
    }

    public class NumberField : UserControl
    {
        private readonly TextBox editor;
        private readonly ActionButton minus, plus;
        private decimal value, minimum, maximum=100;
        private bool syncing;
        public TextBox Editor { get { return editor; } }
        public ActionButton MinusButton { get { return minus; } }
        public ActionButton PlusButton { get { return plus; } }
        public event EventHandler ValueChanged;
        public decimal Minimum {
            get { return minimum; }
            set { if(value>maximum) throw new ArgumentOutOfRangeException("Minimum"); minimum=value; SetValue(Math.Max(this.value,minimum)); }
        }
        public decimal Maximum {
            get { return maximum; }
            set { if(value<minimum) throw new ArgumentOutOfRangeException("Maximum"); maximum=value; SetValue(Math.Min(this.value,maximum)); }
        }
        public decimal Value {
            get { CommitEdit(); return value; }
            set { if(value<minimum || value>maximum || decimal.Truncate(value)!=value) throw new ArgumentOutOfRangeException("Value"); SetValue(value); }
        }
        public string FieldName {
            get { return AccessibleName; }
            set { AccessibleName=value; editor.AccessibleName=value; minus.AccessibleName="Giảm "+value; plus.AccessibleName="Tăng "+value; }
        }
        public NumberField()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw,true);
            BackColor=Color.FromArgb(24,50,79); ForeColor=Color.FromArgb(241,246,255);
            AccessibleRole=AccessibleRole.SpinButton; TabStop=false; Size=new Size(160,52);
            editor=new TextBox { BorderStyle=BorderStyle.None, BackColor=BackColor, ForeColor=ForeColor, Text="0", TextAlign=HorizontalAlignment.Left };
            minus=new ActionButton { Text="−", TabStop=false, AutoSize=false, Padding=Padding.Empty, CornerRadius=10 };
            plus=new ActionButton { Text="+", TabStop=false, AutoSize=false, Padding=Padding.Empty, CornerRadius=10 };
            foreach(var button in new ActionButton[]{minus,plus}) {
                button.BackColor=Color.FromArgb(43,76,116); button.BorderColor=Color.FromArgb(62,98,137);
            }
            minus.Click += delegate { DownButton(); editor.Focus(); editor.SelectAll(); };
            plus.Click += delegate { UpButton(); editor.Focus(); editor.SelectAll(); };
            editor.Leave += delegate { CommitEdit(); Invalidate(); };
            editor.Enter += delegate { Invalidate(); };
            editor.KeyPress += delegate(object sender,KeyPressEventArgs e) { if(!char.IsControl(e.KeyChar) && !char.IsDigit(e.KeyChar)) e.Handled=true; };
            editor.KeyDown += delegate(object sender,KeyEventArgs e) {
                if(e.KeyCode==Keys.Up) { UpButton(); e.SuppressKeyPress=true; }
                else if(e.KeyCode==Keys.Down) { DownButton(); e.SuppressKeyPress=true; }
                else if(e.KeyCode==Keys.Enter) { CommitEdit(); e.SuppressKeyPress=true; }
            };
            Controls.AddRange(new Control[]{editor,minus,plus}); ApplyFonts();
        }
        private void SetValue(decimal next)
        {
            bool changed=value!=next; value=next;
            if(editor != null) {
                syncing=true;
                try { editor.Text=value.ToString("0",System.Globalization.CultureInfo.InvariantCulture); }
                finally { syncing=false; }
            }
            if(changed && ValueChanged!=null) ValueChanged(this,EventArgs.Empty);
        }
        public void CommitEdit()
        {
            if(syncing || editor==null) return;
            decimal parsed;
            if(decimal.TryParse(editor.Text,System.Globalization.NumberStyles.Integer,System.Globalization.CultureInfo.InvariantCulture,out parsed))
                SetValue(Math.Max(minimum,Math.Min(maximum,parsed)));
            else SetValue(value);
        }
        public void UpButton() { if(!Enabled)return; CommitEdit(); SetValue(Math.Min(maximum,value+1)); }
        public void DownButton() { if(!Enabled)return; CommitEdit(); SetValue(Math.Max(minimum,value-1)); }
        private void ApplyFonts()
        {
            if(editor==null)return;
            editor.Font=Font;
            minus.Font=Typography.Create(Math.Max(11,Font.Size*.85f),true); plus.Font=minus.Font;
            PerformLayout();
        }
        protected override void OnFontChanged(EventArgs e) { base.OnFontChanged(e); ApplyFonts(); }
        protected override void OnBackColorChanged(EventArgs e) { base.OnBackColorChanged(e); if(editor!=null)editor.BackColor=BackColor; }
        protected override void OnForeColorChanged(EventArgs e) { base.OnForeColorChanged(e); if(editor!=null)editor.ForeColor=ForeColor; }
        public override Size GetPreferredSize(Size proposedSize) { return new Size(150,Math.Max(52,Font.Height+22)); }
        protected override void OnLayout(LayoutEventArgs e)
        {
            base.OnLayout(e); if(editor==null)return;
            int side=Math.Min(40,Math.Max(28,(int)(32*Font.Size/15)));
            int gap=4, right=Width-8;
            plus.SetBounds(right-side,(Height-side)/2,side,side);
            minus.SetBounds(right-side*2-gap,(Height-side)/2,side,side);
            editor.SetBounds(10,Math.Max(0,(Height-editor.PreferredHeight)/2),Math.Max(1,minus.Left-14),editor.PreferredHeight);
        }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
            using(var path=Shapes.Round(new RectangleF(1,1,Width-2,Height-2),16))
            using(var fill=new SolidBrush(BackColor))
            using(var pen=new Pen(ContainsFocus ? Color.FromArgb(151,210,233) : Color.FromArgb(62,98,137),ContainsFocus ? 1.5f : 1f)) {
                e.Graphics.FillPath(fill,path); e.Graphics.DrawPath(pen,path);
            }
        }
    }

    public class ToggleGlyph : CheckBox
    {
        public ToggleGlyph()
        {
            FlatStyle=FlatStyle.Flat;
            FlatAppearance.BorderSize=0;
            UseVisualStyleBackColor=false;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw,true);
            AutoSize=false; Text=""; Cursor=Cursors.Hand;
            AccessibleRole=AccessibleRole.CheckButton;
        }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
        protected override void OnCheckedChanged(EventArgs e) { base.OnCheckedChanged(e); Invalidate(); }
        protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
        protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
            var bounds=new RectangleF(1,1,Width-2,Height-2);
            using(var path=Shapes.Round(bounds,bounds.Height/2))
            using(var fill=new SolidBrush(Enabled && Checked ? Color.FromArgb(145,210,230) : Color.FromArgb(59,82,111)))
            using(var border=new Pen(Focused && ShowFocusCues ? Color.White : Color.FromArgb(109,159,192),Focused && ShowFocusCues ? 2 : 1)) {
                e.Graphics.FillPath(fill,path); e.Graphics.DrawPath(border,path);
            }
            float diameter=Height-8;
            using(var thumb=new SolidBrush(Checked && Enabled ? Color.FromArgb(22,53,82) : Color.FromArgb(202,215,231)))
                e.Graphics.FillEllipse(thumb,Checked ? Width-diameter-4 : 4,4,diameter,diameter);
        }
    }

    public class SwitchField : UserControl
    {
        private readonly ToggleGlyph toggle;
        private readonly Label caption;
        public event EventHandler CheckedChanged;
        public bool Checked { get { return toggle.Checked; } set { toggle.Checked=value; } }
        public Label CaptionLabel { get { return caption; } }
        public ToggleGlyph ToggleControl { get { return toggle; } }
        public SwitchField()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw,true);
            BackColor=Color.FromArgb(33,61,96); ForeColor=Color.FromArgb(241,246,255);
            AutoSize=true; AutoSizeMode=AutoSizeMode.GrowAndShrink; TabStop=false; Cursor=Cursors.Hand;
            toggle=new ToggleGlyph { AccessibleName="Tự dừng khi hoàn tất" };
            caption=new Label { AutoSize=false, UseMnemonic=false, TextAlign=ContentAlignment.MiddleLeft, BackColor=BackColor, ForeColor=ForeColor, Cursor=Cursors.Hand };
            toggle.CheckedChanged += delegate { if(CheckedChanged!=null)CheckedChanged(this,EventArgs.Empty); };
            caption.Click += delegate { if(Enabled) { toggle.Focus(); Toggle(); } };
            Controls.AddRange(new Control[]{toggle,caption});
        }
        public void Toggle() { if(Enabled)Checked=!Checked; }
        protected override void OnClick(EventArgs e) { base.OnClick(e); Toggle(); }
        protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); if(caption!=null){caption.Text=Text;toggle.AccessibleName=Text;PerformLayout();} }
        protected override void OnForeColorChanged(EventArgs e) { base.OnForeColorChanged(e); if(caption!=null)caption.ForeColor=ForeColor; }
        protected override void OnFontChanged(EventArgs e) { base.OnFontChanged(e); PerformLayout(); }
        private int TrackWidth { get { return (int)(44*Math.Max(1,Font.Size/10)); } }
        private int TrackHeight { get { return (int)(24*Math.Max(1,Font.Size/10)); } }
        public override Size GetPreferredSize(Size proposedSize)
        {
            int leading=TrackWidth+12;
            int width=proposedSize.Width>leading ? proposedSize.Width-leading : 10000;
            Size text=TextRenderer.MeasureText(Text,Font,new Size(width,0),TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
            return new Size(leading+text.Width,Math.Max(TrackHeight+4,text.Height+4));
        }
        protected override void OnLayout(LayoutEventArgs e)
        {
            base.OnLayout(e); if(toggle==null)return;
            toggle.SetBounds(0,Math.Max(0,(Height-TrackHeight)/2),TrackWidth,TrackHeight);
            caption.SetBounds(TrackWidth+12,0,Math.Max(1,Width-TrackWidth-12),Height);
        }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
    }
    public class Artwork : Control
    {
        public Image Image { get; set; }
        public Artwork()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor,true);
            BackColor=Color.Transparent;
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e); e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
            RectangleF bounds=new RectangleF(.5f,.5f,Width-1,Height-1);
            if(Image != null) {
                float fit=Math.Min((float)Width/Image.Width,(float)Height/Image.Height);
                float fittedWidth=Image.Width*fit, fittedHeight=Image.Height*fit;
                bounds=new RectangleF((Width-fittedWidth)/2,(Height-fittedHeight)/2,fittedWidth,fittedHeight);
            }
            using(var path=Shapes.Round(bounds,18))
            {
                var state=e.Graphics.Save(); e.Graphics.SetClip(path);
                if(Image != null)
                {
                    e.Graphics.InterpolationMode=InterpolationMode.HighQualityBicubic;
                    e.Graphics.DrawImage(Image,bounds);
                }
                e.Graphics.Restore(state);
                using(var pen=new Pen(Color.FromArgb(73,111,153))) e.Graphics.DrawPath(pen,path);
            }
        }
    }

    public class SceneCard : Control
    {
        public int PreferredHeight { get; set; }
        public Image Image { get; set; }
        public string Caption { get; set; }
        public string Subtitle { get; set; }
        public SceneCard()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw,true);
            Caption="Mỗi ngày, một chút tiến độ.";
            Subtitle="Sẵn sàng cho một lượt chạy mới?";
            BackColor=Color.FromArgb(33,61,96);
            AutoSize=true;
            PreferredHeight=190;
        }
        public override Size GetPreferredSize(Size proposedSize)
        {
            return new Size(proposedSize.Width,Math.Max(PreferredHeight,Font.Height*9));
        }
        protected override void OnPaintBackground(PaintEventArgs e) { Shapes.PaintBackground(e.Graphics,this); }
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
            using(var path=Shapes.Round(new RectangleF(.5f,.5f,Width-1,Height-1),24)) {
                var state=e.Graphics.Save(); e.Graphics.SetClip(path);
                if(Image != null) {
                    float scale=Math.Max((float)Width/Image.Width,(float)Height/Image.Height);
                    float w=Image.Width*scale,h=Image.Height*scale;
                    e.Graphics.InterpolationMode=InterpolationMode.HighQualityBicubic;
                    e.Graphics.DrawImage(Image,(Width-w)/2,(Height-h)/2,w,h);
                }
                using(var veil=new LinearGradientBrush(ClientRectangle,Color.FromArgb(18,22,53,83),Color.FromArgb(235,20,43,78),90f))
                    e.Graphics.FillRectangle(veil,ClientRectangle);
                using(var small=Typography.Create(Font.Size*.85f,true))
                using(var title=Typography.Create(Font.Size*2f,true))
                using(var text=Typography.Create(Font.Size,false)) {
                    TextRenderer.DrawText(e.Graphics,"VÀO NHỊP NGÀY MỚI",small,new Rectangle(24,20,Width-48,small.Height+6),Color.FromArgb(235,248,255),TextFormatFlags.NoPadding | TextFormatFlags.PreserveGraphicsClipping | TextFormatFlags.PreserveGraphicsTranslateTransform);
                    int subtitleHeight=text.Height+8;
                    var titleSize=TextRenderer.MeasureText(Caption,title,new Size(Math.Max(1,Width-48),0),TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.PreserveGraphicsClipping | TextFormatFlags.PreserveGraphicsTranslateTransform);
                    int titleTop=Math.Max(48,Height-30-subtitleHeight-titleSize.Height);
                    TextRenderer.DrawText(e.Graphics,Caption,title,new Rectangle(24,titleTop,Width-48,titleSize.Height+2),Color.White,TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.PreserveGraphicsClipping | TextFormatFlags.PreserveGraphicsTranslateTransform);
                    TextRenderer.DrawText(e.Graphics,Subtitle,text,new Rectangle(24,Height-24-subtitleHeight,Width-48,subtitleHeight),Color.FromArgb(222,238,250),TextFormatFlags.NoPadding | TextFormatFlags.EndEllipsis | TextFormatFlags.PreserveGraphicsClipping | TextFormatFlags.PreserveGraphicsTranslateTransform);
                }
                e.Graphics.Restore(state);
                using(var pen=new Pen(Color.FromArgb(96,153,185))) e.Graphics.DrawPath(pen,path);
            }
        }
    }

    public class WallpaperPanel : Panel
    {
        private Bitmap blurred;
        public WallpaperPanel()
        {
            DoubleBuffered=true;
            SetStyle(ControlStyles.ResizeRedraw,true);
            BackColor=Color.FromArgb(23,40,68);
        }
        public void SetWallpaper(Image source)
        {
            var previous=blurred;
            // Render a soft, low frequency background; never modify the source file.
            blurred=new Bitmap(64,Math.Max(1,(int)(64f*source.Height/source.Width)));
            using(var g=Graphics.FromImage(blurred)) {
                g.InterpolationMode=InterpolationMode.HighQualityBicubic;
                g.DrawImage(source,0,0,blurred.Width,blurred.Height);
            }
            if(previous != null) previous.Dispose();
            Invalidate(true);
        }
        protected override void OnPaintBackground(PaintEventArgs e)
        {
            PaintWallpaper(e.Graphics);
        }
        public void PaintWallpaper(Graphics graphics)
        {
            if(Width <= 0 || Height <= 0) return;
            using(var fill=new SolidBrush(BackColor)) graphics.FillRectangle(fill,ClientRectangle);
            if(blurred != null) {
                float scale=Math.Max((float)Width/blurred.Width,(float)Height/blurred.Height);
                float w=blurred.Width*scale,h=blurred.Height*scale;
                graphics.InterpolationMode=InterpolationMode.HighQualityBilinear;
                graphics.DrawImage(blurred,(Width-w)/2,(Height-h)/2,w,h);
            }
            using(var veil=new LinearGradientBrush(ClientRectangle,
                Color.FromArgb(222,39,96,132),Color.FromArgb(245,37,38,93),90f))
                graphics.FillRectangle(veil,ClientRectangle);
        }
        protected override void Dispose(bool disposing)
        {
            if(disposing && blurred != null) { blurred.Dispose(); blurred=null; }
            base.Dispose(disposing);
        }
    }

    public static class WindowTheme
    {
        [DllImport("dwmapi.dll")] private static extern int DwmSetWindowAttribute(IntPtr window,int attribute,ref int value,int size);
        [DllImport("user32.dll")] private static extern bool RedrawWindow(IntPtr window,IntPtr rectangle,IntPtr region,uint flags);
        public static void RefreshAppearance(Control root)
        {
            if(root.IsDisposed || !root.IsHandleCreated) return;
            // Include child and non-client areas (native scrollbars), after layout settles.
            const uint Invalidate=0x0001, Erase=0x0004, AllChildren=0x0080, UpdateNow=0x0100, Frame=0x0400;
            RedrawWindow(root.Handle,IntPtr.Zero,IntPtr.Zero,Invalidate | Erase | AllChildren | UpdateNow | Frame);
        }
        public static void Apply(Form form)
        {
            try {
                int dark=1; if(DwmSetWindowAttribute(form.Handle,20,ref dark,4) != 0) DwmSetWindowAttribute(form.Handle,19,ref dark,4);
                int round=2; DwmSetWindowAttribute(form.Handle,33,ref round,4);
                int caption=ColorTranslator.ToWin32(Color.FromArgb(23,40,68));
                DwmSetWindowAttribute(form.Handle,35,ref caption,4);
            }
            catch(DllNotFoundException) { } catch(EntryPointNotFoundException) { }
        }
    }
}
