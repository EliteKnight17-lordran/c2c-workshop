import Counter from "./Counter.jsx";

// ==================== EDIT ME (Lab 1) ====================
const NAME = "Julian Miguel U. Vibar";
const COURSE = "BS Computer Engineering, NU Fairview";
const BIO =
  "I build things from circuits to cloud. Today I deployed this page to AWS with Terraform.";

// Your photo: put a file in app/public/ (e.g. me.jpg) and write "/me.jpg",
// or use your GitHub picture: "https://github.com/YOUR-USERNAME.png"
const PHOTO = "https://github.com/EliteKnight17-lordran.png";
// ================== END OF EDIT ME =======================

export default function App() {
  return (
    <main className="card">
      <img className="photo" src={PHOTO} alt={`Photo of ${NAME}`} />
      <h1>{NAME}</h1>
      <p className="course">{COURSE}</p>
      <p>{BIO}</p>
      <Counter />
      <footer>
        S3 + CloudFront · API Gateway + Lambda + DynamoDB · built with Terraform
      </footer>
    </main>
  );
}
