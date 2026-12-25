import org.schabi.newpipe.extractor.*; import org.schabi.newpipe.extractor.downloader.*; import org.schabi.newpipe.extractor.stream.*; import org.schabi.newpipe.extractor.localization.*;
import java.net.*; import java.net.http.*; import java.util.*;
public class T {
  static class D extends Downloader { HttpClient c=HttpClient.newBuilder().followRedirects(HttpClient.Redirect.NORMAL).build();
    public Response execute(Request r) throws java.io.IOException { var b=HttpRequest.newBuilder(URI.create(r.url())); b.header("User-Agent","Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0");
      for (var e:r.headers().entrySet()) for (var v:e.getValue()) { if(e.getKey().equalsIgnoreCase("user-agent")) b.setHeader(e.getKey(),v); else try{b.header(e.getKey(),v);}catch(Exception x){} }
      b.method(r.httpMethod(), r.dataToSend()==null?HttpRequest.BodyPublishers.noBody():HttpRequest.BodyPublishers.ofByteArray(r.dataToSend()));
      try { var s=c.send(b.build(),HttpResponse.BodyHandlers.ofString()); return new Response(s.statusCode(),"",s.headers().map(),s.body(),s.uri().toString()); } catch(InterruptedException e){throw new java.io.IOException(e);} } }
  public static void main(String[] a) throws Exception { NewPipe.init(new D(), new Localization("en","GB"), new ContentCountry("LK"));
    for (String id : a) { try { long t=System.currentTimeMillis(); var i=StreamInfo.getInfo(ServiceList.YouTube,"https://www.youtube.com/watch?v="+id);
      System.out.println(id+" "+i.getName()+" audio="+i.getAudioStreams().size()+" ms="+(System.currentTimeMillis()-t));
      for (var s:i.getAudioStreams()) { String u=s.getContent(); String q=u.replaceAll("^[^?]*\\?",""); String cl=""; for(String p:q.split("&")) if(p.startsWith("c=")||p.startsWith("clen=")||p.startsWith("expire=")) cl+=p+" ";
        for (String rg : new String[]{"bytes=0-99999","bytes=0-"}) { var h=(HttpURLConnection)new URL(u).openConnection(); h.setRequestProperty("Range",rg); h.setRequestProperty("User-Agent","Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"); System.out.println("  "+s.getFormat()+" "+s.getAverageBitrate()+" "+s.getItag()+" "+s.getDeliveryMethod()+" "+cl+rg+" -> "+h.getResponseCode()); h.disconnect(); } }
    } catch(Throwable e){ System.out.println(id+" FAIL "+e); } } } }
